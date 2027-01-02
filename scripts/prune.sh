#!/usr/bin/env bash
# Remove CI-unneeded clang revisions and, by default, repo git object databases.
# Set KEEP_GIT=1 if a future build step needs git history/object access.
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$SRC"

CLANG_DIR=prebuilts/clang/host/linux-x86
if [[ -d "$CLANG_DIR" ]]; then
  keep="$(grep -rhoE 'clang-r[0-9]+[a-z]?' build/soong build/make/core \
    build/make/target "$ROM_VENDOR_DIR/build" "$ROM_VENDOR_DIR/config" \
    "$CLANG_DIR/Android.bp" 2>/dev/null \
    | sort -u | tr '\n' ' ')"
  echo "[prune] clang revisions to keep: ${keep} clang-stable"
  for dir in "$CLANG_DIR"/clang-r*; do
    [[ -d "$dir" ]] || continue
    name="$(basename "$dir")"
    [[ " $keep " == *" $name "* ]] && continue
    echo "[prune] removing $dir ($(du -sh "$dir" | cut -f1))"
    rm -rf "$dir"
  done
fi

if [[ "${KEEP_GIT:-0}" != 1 ]]; then
  echo "[prune] removing .repo project object stores"
  du -sh .repo/project-objects .repo/projects 2>/dev/null || true
  rm -rf .repo/project-objects .repo/projects
fi

df -h "$ROM_ROOT"
sudo btrfs filesystem usage -T "$ROM_ROOT" 2>/dev/null | head -8 || true

# Drop source directories blossom does not need, but only the ones that nothing
# else in the tree references (see scripts/trim.py). On for Android 16 and newer; TRIM=0 or 1 overrides.
# The Android version comes from the ROM manifest (android-NN.0.0_rX), else the branch name.
android="$(grep -rhoE 'android-[0-9]+\.[0-9]' .repo/manifests --include='*.xml' 2>/dev/null \
  | grep -oE '[0-9]+\.' | tr -d . | sort -n | tail -n1 || true)"
if [[ -z "$android" ]]; then
  case "$ROM_BRANCH" in lineage-23*|lineage-24*|16*|17*) android=16 ;; *) android=0 ;; esac
fi
TRIM="${TRIM:-$(( android >= 16 ? 1 : 0 ))}"
echo "[prune] Android ${android}: trim=${TRIM}"
[[ -z "${GITHUB_ENV:-}" ]] || echo "ANDROID_VERSION=$android" >> "$GITHUB_ENV"
if [[ "$TRIM" == 1 ]]; then
  mkdir -p "$ROM_ROOT/diagnostics"
  python3 "$REPO_DIR/scripts/trim.py" "$SRC" "$REPO_DIR/manifests/$ROM_VERSION/trim.list" \
    --apply --report "$ROM_ROOT/diagnostics/trim-report.txt"
  df -h "$ROM_ROOT"
fi
