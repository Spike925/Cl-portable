#!/usr/bin/env bash
# Keep worker disks on standby. Every branch mergerfs searches costs a network round
# trip, which slowed builds by more than 30x, so they join only when local space is low.
# Args: mountpoint, local branch, file listing one worker mount per line, [now]
set -uo pipefail
mnt="$1" local_branch="$2" list="$3" now="${4:-}"
limit_gb="${POOL_OVERFLOW_GB:-12}"
while mountpoint -q "$mnt"; do
  free_gb="$(df --output=avail -BG "$local_branch" | tail -n1 | tr -dc 0-9)"
  if [[ "$now" == now ]] || (( free_gb < limit_gb )); then
    while read -r branch; do
      sudo setfattr -n user.mergerfs.branches -v "+>$branch" "$mnt/.mergerfs" ||
        echo "[pool] could not add $branch"
    done < "$list"
    echo "[pool] ${free_gb}G free locally: worker disks added to out/ (the build will be slower)"
    exit 0
  fi
  sleep 30
done
