#!/usr/bin/env bash
# Execute one build window.
# Usage: build-stage.sh <deadline_epoch> [resumed=0|1] [target]
# Writes: $ROM_ROOT/status = done | timeout | failed
set -uo pipefail
source "$(dirname "$0")/env.sh"
source "$(dirname "$0")/rbe.sh"
# ulimit is process-local, so set it in this shell before starting Soong.
ulimit -n 65535 || true
DEADLINE="$1"
RESUMED="${2:-0}"
TARGET="${3:-$BUILD_TARGET}"
cd "$SRC"

# A stuck lunch once held the job until GitHub killed it. Try it in a child shell
# with a time limit first, so a hang fails in minutes and names itself.
probe=0
timeout --foreground -k 30 "${LUNCH_TIMEOUT:-900}" bash -c 'source "$REPO_DIR/scripts/lunch.sh"' || probe=$?
if (( probe == 124 || probe == 137 )); then
  echo "::error::lunch did not finish in time (check the out/ mount if pooled storage is on)"
  echo failed > "$ROM_ROOT/status"
  exit 0
fi

set +u
if ! source "$REPO_DIR/scripts/lunch.sh"; then
  echo failed > "$ROM_ROOT/status"
  exit 1
fi
set -u

rbe_setup

if [[ "$RESUMED" == 1 ]]; then
  # On a fresh runner, synced sources are newer than restored out/. Give source
  # files a stable old mtime so ninja can reuse completed outputs from earlier stages.
  echo "[stage] setting source mtimes to the baseline timestamp"
  find . -path ./out -prune -o -path ./.repo -prune -o -print0 \
    | xargs -0 -P"$(nproc)" -n 5000 touch -h -d @946684800 -- 2>/dev/null || true
  for f in device/mediatek/sepolicy_vndr/basic/non_plat/genfs_contexts "$ROM_VENDOR_DIR/config/Android.mk"; do
    if [[ -f "$f" ]]; then touch "$f"; fi
  done
fi

NOW="$(date +%s)"
SECS=$((DEADLINE - NOW))
echo "[stage] build time remaining: $((SECS / 60)) minutes"
if (( SECS < 600 )); then
  echo timeout > "$ROM_ROOT/status"
  exit 0
fi

JOBS="${BUILD_JOBS:-$(nproc)}"

# Keep Go (soong_build and friends) from growing past what the runner can hold,
# and keep the VM responsive by killing the biggest process if memory runs out.
export GOMEMLIMIT="${GOMEMLIMIT:-7GiB}"
export GOGC="${GOGC:-50}"
"$REPO_DIR/scripts/mem-guard.sh" start || true
# Java/Rust run only on this runner: cap how many run at once so it never swaps itself to death.
python3 -I "$REPO_DIR/scripts/java-limit.py" "$SRC" "${JAVA_JOBS:-4}" &
JAVA_LIMIT_PID=$!

# soong_build is started with `env -i`, so the GOGC exported above never reaches it.
# Write it into soong_ui's launch env: collect garbage sooner = less swapping.
SOONG_GO="$SRC/build/soong/ui/build/soong.go"
gogc="${SOONG_GOGC:-$(( ${ANDROID_VERSION:-0} >= 16 ? 20 : 40 ))}"
if sed -i "s|invocationEnv := make(map\[string\]string)|invocationEnv := map[string]string{\"GOGC\": \"$gogc\"}|" "$SOONG_GO" 2>/dev/null \
   && grep -q 'invocationEnv := map\[string\]string{"GOGC"' "$SOONG_GO"; then
  echo "[stage] soong_build GOGC=$gogc"
else
  echo "::warning::could not set GOGC for soong_build (soong.go differs)"
fi

# Put the build in its own cgroup with a soft memory ceiling (memory.high). When
# soong_build wants more than the ceiling the kernel throttles and swaps out only
# that cgroup, instead of reclaiming pages from the runner agent and sshd. That
# is what turns "VM starved -> hosted runner lost communication" into a slow but
# alive build. Best effort: silently skipped if cgroup v2 is not writable.
if [[ -z "${BUILD_MEM_HIGH:-}" ]]; then
  _total_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
  BUILD_MEM_HIGH="$(( _total_mb - (${ANDROID_VERSION:-0} >= 16 ? 3500 : 3072) ))M"
fi
CG=/sys/fs/cgroup/blossombuild
if [[ -f /sys/fs/cgroup/cgroup.controllers ]] && grep -qw memory /sys/fs/cgroup/cgroup.controllers; then
  sudo sh -c "echo +memory > /sys/fs/cgroup/cgroup.subtree_control" 2>/dev/null || true
  if sudo mkdir -p "$CG" 2>/dev/null \
     && sudo sh -c "echo $BUILD_MEM_HIGH > $CG/memory.high && echo $$ > $CG/cgroup.procs" 2>/dev/null; then
    echo "[stage] build cgroup $CG memory.high=$BUILD_MEM_HIGH"
  else
    echo "[stage] build cgroup not available; continuing without memory.high"
  fi
fi

set +e
# Android 16+: the 48G swapfile is only for Soong's analysis; give the disk back afterwards.
SHRINK_PID=""
if (( ${ANDROID_VERSION:-0} >= 16 )) && [[ -f /mnt/blossom-build.swap ]] && (( $(stat -c %s /mnt/blossom-build.swap) > 30 * 1024 * 1024 * 1024 )); then
  BUILD_LOG="$ROM_ROOT/diagnostics/build.log" "$REPO_DIR/scripts/shrink-swap.sh" "$PWD" 8 &
  SHRINK_PID=$!
fi
# Keep a copy of the build output so progress can be published and tailed.
mkdir -p "$ROM_ROOT/diagnostics"
BUILD_LOG="$ROM_ROOT/diagnostics/build.log"
: > "$BUILD_LOG"
"$REPO_DIR/scripts/progress.sh" start || true
# Experiment: build every Java compile step first, then the rest.
java_rc=0
if [[ "${JAVA_FIRST:-0}" == 1 ]]; then
  ui() { timeout -s INT -k 600 "$(( DEADLINE - $(date +%s) ))" build/soong/soong_ui.bash --make-mode "$@" 2>&1 | tee -a "$BUILD_LOG"; return "${PIPESTATUS[0]}"; }
  java=()
  if ui nothing; then
    mapfile -t java < <(for rule in g.java.javac g.java.kotlinc g.java.turbine; do
      prebuilts/build-tools/linux-x86/bin/ninja -f "out/combined-${TARGET_PRODUCT}.ninja" -t targets rule "$rule"
    done | sort -u)
  else
    java_rc=$?
  fi
  if (( java_rc == 0 && ${#java[@]} > 0 )); then
    echo "[java-first] building ${#java[@]} Java outputs before everything else"
    ui "${java[@]}" -j"$JOBS" -k || java_rc=$?
  elif (( java_rc == 0 )); then
    echo "::warning::[java-first] found no Java outputs; building normally"
  fi
  SECS=$(( DEADLINE - $(date +%s) ))
  (( SECS > 60 )) || java_rc=124
fi
if (( java_rc == 124 )); then
  rc=124   # out of time: the next stage continues
elif [[ "${LIVE_STATUS:-0}" == 1 && -t 1 ]]; then
  # script(1) gives the build a real terminal, so progress stays on one line.
  script -qefac "$(printf '%q ' timeout -s INT -k 600 "$SECS" build/soong/soong_ui.bash --make-mode "$TARGET" "-j$JOBS" -k)" "$BUILD_LOG"
  rc=$?
else
  timeout -s INT -k 600 "$SECS" build/soong/soong_ui.bash --make-mode "$TARGET" -j"$JOBS" -k 2>&1 | tee -a "$BUILD_LOG"
  rc=${PIPESTATUS[0]}
fi
set -e
rbe_cleanup
[[ -z "$SHRINK_PID" ]] || kill "$SHRINK_PID" 2>/dev/null || true
"$REPO_DIR/scripts/progress.sh" stop || true
"$REPO_DIR/scripts/mem-guard.sh" stop || true
kill "$JAVA_LIMIT_PID" 2>/dev/null || true
# Show the memory trace in the job log (the artifact is not readable if the job dies).
if [[ -f "$ROM_ROOT/diagnostics/mem.log" ]]; then
  echo "[mem] peak/guard summary:"
  grep -E '^!!!|^===' "$ROM_ROOT/diagnostics/mem.log" | tail -n 20 || true
  echo "[mem] last samples:"
  tail -n 25 "$ROM_ROOT/diagnostics/mem.log" || true
  echo "[mem] lowest MemAvailable (MB):"
  grep -oE 'avail=[0-9]+' "$ROM_ROOT/diagnostics/mem.log" | cut -d= -f2 | sort -n | head -1 || true
fi
case "$rc" in
  0)   echo done > "$ROM_ROOT/status" ;;
  124) echo timeout > "$ROM_ROOT/status" ;;
  *)   echo failed > "$ROM_ROOT/status" ;;
esac

echo "[stage] soong rc=$rc status=$(cat "$ROM_ROOT/status")"
case "$(cat "$ROM_ROOT/status")" in
  done)    "$REPO_DIR/scripts/progress.sh" final "stage ${STAGE:-?} finished: ROM built" success || true ;;
  timeout) "$REPO_DIR/scripts/progress.sh" final "stage ${STAGE:-?} hit its deadline, next stage resumes" success || true ;;
  *)       "$REPO_DIR/scripts/progress.sh" final "stage ${STAGE:-?} FAILED, see the job log" failure || true ;;
esac
df -h "$ROM_ROOT"
du -sh out 2>/dev/null || true
exit 0
