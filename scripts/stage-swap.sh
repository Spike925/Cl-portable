#!/usr/bin/env bash
# Disk swap after sync and prune. Android 16+ follows kitsunee02/miku-blossom:
# 16G zram plus a 48G swapfile for Soong's analysis (shrunk again afterwards).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if (( ${ANDROID_VERSION:-0} < 16 )); then
  exec bash "$here/enable-swap.sh" 30
fi
# Give blocks freed inside the workspace image back to the host, so the swapfile does not fill the disk.
sudo fstrim -v "${ROM_ROOT:-/home/runner/rom}" || true
if [[ -b /dev/zram0 ]] && sudo swapoff /dev/zram0; then
  sudo zramctl --reset /dev/zram0
  Z="$(sudo zramctl --find --size 16G --algorithm zstd)" && sudo mkswap -q "$Z" && sudo swapon -p 100 "$Z" \
    || echo "::warning::could not recreate zram"
fi
# A resumed stage needs the disk for the restored out/, and usually no new analysis.
size=48
[[ "${RESUMED:-0}" == 1 ]] && size=12
KEEP_FREE_MB="${KEEP_FREE_MB:-12288}" bash "$here/enable-swap.sh" "$size"
