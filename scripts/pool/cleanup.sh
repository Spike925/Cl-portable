#!/usr/bin/env bash
# Detach the merged out/ directory and its SSHFS branches before workers exit.
set -euo pipefail
source "$(dirname "$0")/../env.sh"

if mountpoint -q "$SRC/out"; then
  sudo umount -l "$SRC/out" || echo "::warning::[pool] could not detach merged out/ mount"
fi
for target in "$RUNNER_TEMP"/pool-branches/*; do
  [[ -d "$target" ]] || continue
  if mountpoint -q "$target"; then
    sudo umount -l "$target" || echo "::warning::[pool] could not detach worker mount $target"
  fi
done
