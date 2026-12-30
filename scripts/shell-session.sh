#!/usr/bin/env bash
# Manual mode: everything is prepared, nothing is built. Open SSH and wait for the user.
set -euo pipefail
source "$(dirname "$0")/env.sh"
END=$(( JOB_START + 320 * 60 ))   # leaves 35 min to save out/ before the 355 min job limit
rm -f /tmp/ci-stop /tmp/ci-abort

sudo apt-get install -y -qq tmux byobu >/dev/null
mkdir -p "$HOME/.byobu"
printf 'set -g mouse on\nset -g history-limit 100000\n' | tee -a "$HOME/.byobu/.tmux.conf" >> "$HOME/.tmux.conf"
if [[ -n "${RBE_API_KEY:-}" ]]; then
  (umask 077; printf '%s\n' "$RBE_API_KEY" > "$HOME/.rbe-key")
fi

# Give the SSH shell the same settings the workflow steps have.
{
  for v in ROM_ROOT SRC REPO_DIR DEVICE ROM_VERSION BUILD_FLAVOR LUNCH_TARGET BUILD_TARGET \
           BUILD_USERNAME BUILD_HOSTNAME STAGE CC_WRAPPER CXX_WRAPPER BUILD_JOBS DISTCC_ACTIVE \
           DISTCC_HOSTS NINJA_HIGHMEM_NUM_JOBS TZ LC_ALL SKIP_ABI_CHECKS USE_CCACHE; do
    [[ -z "${!v:-}" ]] || printf 'export %s=%q\n' "$v" "${!v}"
  done
  printf 'export ROM_END=%q\n' "$END"
  # Stage 2 onwards starts from the previous stage's restored out/.
  printf 'export ROM_RESUMED=%q\n' "$(( STAGE > 1 ))"
} > "$HOME/.rom-env"
printf '\nsource ~/.rom-env && cd "$SRC"\n' >> "$HOME/.bashrc"

sudo tee /usr/local/bin/rom >/dev/null <<'ROM'
#!/usr/bin/env bash
source /home/runner/.rom-env
BUILD_JOBS="${JOBS:-${BUILD_JOBS:-$(nproc)}}"; export BUILD_JOBS LIVE_STATUS=1
if [[ "${ROM_RBE:-0}" == 1 ]]; then   # BuildBuddy instead of the distcc workers
  [[ -s "$HOME/.rbe-key" ]] || { echo "no RBE_API_KEY secret in this session"; exit 1; }
  unset DISTCC_ACTIVE DISTCC_HOSTS CC_WRAPPER CXX_WRAPPER
  RBE_API_KEY="$(cat "$HOME/.rbe-key")"; export RBE_API_KEY
  BUILD_JOBS="${JOBS:-$(nproc)}"
fi
case "${1:-}" in
  build) resumed=0
         rm -f "$ROM_ROOT/status"   # the tracker reads this to report the result
         # Reset source times only once, so later edits are still picked up.
         [[ "$ROM_RESUMED" == 1 && ! -e /tmp/rom-mtimes-reset ]] && resumed=1 && touch /tmp/rom-mtimes-reset
         bash "$REPO_DIR/scripts/build-stage.sh" $(( ROM_END - 300 )) "$resumed" "${2:-$BUILD_TARGET}"
         result="$(cat "$ROM_ROOT/status")"; echo "result: $result"
         if [[ "$result" == timeout ]]; then
           echo '["SENDING THE SAVED OUTPUT TO THE NEXT STAGE"]'
           touch /tmp/ci-stop
         fi ;;
  space) df -h "$ROM_ROOT" "$SRC/out" 2>/dev/null; echo "minutes left: $(( (ROM_END - $(date +%s)) / 60 ))" ;;
  pool-on) bash "$REPO_DIR/scripts/pool/overflow.sh" "$SRC/out" "$ROM_ROOT/.pool-local/out" "$ROM_ROOT/.pool-remotes" now ;;
  pool-off) # Back to local out/. Files already written to worker disks are lost.
         [[ -d "$ROM_ROOT/.pool-local/out" ]] || { echo "pool is not in use"; exit 0; }
         sudo pkill -9 mergerfs   # first: a stuck mount blocks every command that touches it
         sudo umount -l "$SRC/out" && rmdir "$SRC/out" && mv "$ROM_ROOT/.pool-local/out" "$SRC/out" && echo "out/ is local now" ;;
  done)  touch /tmp/ci-stop; echo "closing: a ROM zip is uploaded; an unfinished build goes to the next stage" ;;
  stop)  touch /tmp/ci-abort /tmp/ci-stop; echo "closing without a next stage" ;;
  *)     echo "usage: rom build [target] | rom space | rom pool-on | rom pool-off | rom done | rom stop" ;;
esac
ROM
sudo chmod 755 /usr/local/bin/rom
printf '#!/bin/sh\nROM_RBE=1 exec rom build "$@"\n' | sudo tee /usr/local/bin/rbe_auto >/dev/null
sudo chmod 755 /usr/local/bin/rbe_auto

bash "$REPO_DIR/scripts/start-tracker.sh" || true
bash "$REPO_DIR/scripts/start-debug-ssh.sh"
IP="$(tailscale ip -4 | head -n1)"
cat <<MSG

==================== READY: nothing is building ====================
  ssh ci-debug@$IP
  sudo -u runner -i
  byobu                     # keeps the build alive; scroll with the mouse or F7
  rom build                 # distcc workers; rbe_auto uses BuildBuddy instead; or: source build/envsetup.sh; lunch $LUNCH_TARGET; m $BUILD_TARGET
  rom done                  # when finished
  Session closes in $(( (END - $(date +%s)) / 60 )) minutes.
====================================================================
MSG

while [[ ! -e /tmp/ci-stop ]] && (( $(date +%s) < END )); do sleep 15; done

status=shell
# A build that ran but did not finish is saved, so the Build workflow can resume it.
[[ -d "$SRC/out/soong" ]] && status=timeout
for zip in "$SRC/out/target/product/$DEVICE"/*.zip; do
  [[ -f "$zip" && "$zip" != *target_files* && "$zip" != *-ota-* ]] && status=done
done
[[ -e /tmp/ci-abort && "$status" == timeout ]] && status=shell
echo "$status" > "$ROM_ROOT/status"
if [[ "$status" == timeout ]]; then
  msg='["SENDING THE SAVED OUTPUT TO THE NEXT STAGE"]'
  echo "$msg"
  for tty in /dev/pts/[0-9]*; do   # show it in every open SSH terminal
    printf '\n%s\n' "$msg" | timeout 5 sudo tee "$tty" >/dev/null 2>&1 || true
  done
fi
echo "[shell] session closed, status=$status"
