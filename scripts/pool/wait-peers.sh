#!/usr/bin/env bash
# Wait until the worker jobs publish their Tailscale storage endpoints.
set -euo pipefail
source "$(dirname "$0")/../distcc-artifacts.sh"
stage="${1:?stage is required}"
expected="${2:-19}"
wait_seconds="${3:-600}"
prefix="pool-peer-stage-${stage}-node-"
deadline=$((SECONDS + wait_seconds))

count_peers() {
  local names
  names="$(artifact_names)" || return 1
  grep -cE "^${prefix}[0-9]+$" <<<"$names" || true
}

count=0
api_error=false
while (( SECONDS < deadline )); do
  if ! count="$(count_peers)"; then
    echo "[pool] artifact API is rate-limited or unavailable; trying artifact download instead"
    api_error=true
    break
  fi
  [[ "$count" =~ ^[0-9]+$ ]] || count=0
  echo "[pool] worker storage endpoints ready: $count/$expected"
  (( count >= expected )) && break
  sleep 60
done

echo "count=$count" >> "$GITHUB_OUTPUT"
echo "api_error=$api_error" >> "$GITHUB_OUTPUT"
if [[ "$api_error" == true ]]; then
  echo "::warning::[pool] worker list could not be read; attempting artifact download anyway"
elif (( count == 0 )); then
  echo "::warning::[pool] no worker storage disks arrived; using the local workspace"
elif (( count < expected )); then
  echo "::warning::[pool] only $count of $expected worker disks arrived; mounting the available disks"
fi
