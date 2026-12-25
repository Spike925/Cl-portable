#!/usr/bin/env bash
# Package only the pruned Clang prebuilts needed by remote distcc workers.
set -euo pipefail
source "$(dirname "$0")/env.sh"

CLANG_DIR="$SRC/prebuilts/clang/host/linux-x86"
[[ -d "$CLANG_DIR" ]] || { echo "::warning::[distcc] Clang directory is missing; worker pool disabled"; exit 1; }
COORDINATOR_IP="$(tailscale ip -4 2>/dev/null | head -n1)"
[[ "$COORDINATOR_IP" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "::warning::[distcc] coordinator has no Tailscale IPv4 address; worker pool disabled"
  exit 1
}

ARCHIVE="$RUNNER_TEMP/distcc-toolchain.tar.zst"
printf '%s\n' "$COORDINATOR_IP" > "$RUNNER_TEMP/distcc-coordinator-ip"
rm -f "$ARCHIVE"
echo "[distcc] packaging pruned Clang toolchains for 10 workers"
tar --use-compress-program='zstd -T0 -1' -cf "$ARCHIVE" -C "$SRC" \
  prebuilts/clang/host/linux-x86 \
  -C "$RUNNER_TEMP" distcc-coordinator-ip
ls -lh "$ARCHIVE"
echo "ready=true" >> "$GITHUB_OUTPUT"
