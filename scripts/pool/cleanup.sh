#!/usr/bin/env bash
# Detach the merged source tree and its SSHFS branches before workers exit.
set -euo pipefail
source "$(dirname "$0")/../env.sh"

if mountpoint -q "$SRC"; then
  sudo umount -l "$SRC" || echo "::warning::[pool] could not detach merged source mount"
fi
for target in "$RUNNER_TEMP"/pool-branches/*; do
  [[ -d "$target" ]] || continue
  if mountpoint -q "$target"; then
    sudo umount -l "$target" || echo "::warning::[pool] could not detach worker mount $target"
  fi
done
