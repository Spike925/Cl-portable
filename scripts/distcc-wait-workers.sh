#!/usr/bin/env bash
# Wait a bounded time for ready workers and report whichever are available.
set -euo pipefail
source "$(dirname "$0")/distcc-artifacts.sh"
stage="$1"
expected="${2:-20}"
wait_seconds="${3:-600}"
deadline=$(( $(date +%s) + wait_seconds ))
count=0

while :; do
  names="$(gh api --paginate \
    "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/artifacts" \
    --jq '.artifacts[] | select(.expired == false) | .name' 2>/dev/null || true)"
  count=0
  for node in $(seq 1 "$expected"); do
    if grep -Fxq -- "$(peer_artifact_name "$stage" "$node")" <<<"$names"; then
      count=$((count + 1))
    fi
  done
  echo "[distcc] ready workers: $count/$expected"
  if (( count == expected || $(date +%s) >= deadline )); then break; fi
  sleep 15
done
echo "count=$count" >> "$GITHUB_OUTPUT"
if (( count == 0 )); then
  echo "::warning::[distcc] no workers became ready; using the normal local/RBE path"
fi
