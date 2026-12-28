#!/usr/bin/env bash
# Wait until the worker jobs publish their Tailscale storage endpoints.
set -euo pipefail
stage="${1:?stage is required}"
expected="${2:-19}"
wait_seconds="${3:-600}"
quiet_seconds="${4:-90}"
prefix="pool-peer-stage-${stage}-node-"
deadline=$((SECONDS + wait_seconds))
last_count=-1
last_change=$SECONDS

count_peers() {
  gh api "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/artifacts?per_page=100" \
    --jq "[.artifacts[] | select(.name | startswith(\"${prefix}\")) | select(.expired == false)] | length"
}

count=0
while (( SECONDS < deadline )); do
  count="$(count_peers)"
  [[ "$count" =~ ^[0-9]+$ ]] || count=0
  echo "[pool] worker storage endpoints ready: $count/$expected"
  (( count >= expected )) && break
  if (( count != last_count )); then
    last_count="$count"
    last_change=$SECONDS
  elif (( SECONDS - last_change >= quiet_seconds )); then
    echo "[pool] peer count has been stable for ${quiet_seconds}s; continuing with available disks"
    break
  fi
  sleep 20
done

echo "count=$count" >> "$GITHUB_OUTPUT"
if (( count == 0 )); then
  echo "::warning::[pool] no worker storage disks arrived; using the local workspace"
elif (( count < expected )); then
  echo "::warning::[pool] only $count of $expected worker disks arrived; mounting the available disks"
fi
