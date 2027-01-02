#!/usr/bin/env bash
# Worker side: publish /mnt/pool over SSH for the coordinator.
set -euo pipefail
source "$(dirname "$0")/common.sh"
stage="${1:?stage is required}"
node="${2:?node is required}"
key_artifact="pool-key-stage-$stage"

if ! wait_artifact "$key_artifact" 3600; then
  echo "ready=false" >> "$GITHUB_OUTPUT"
  echo "::warning::[pool] coordinator did not publish its SSH key"
  exit 0
fi

mkdir -p "$RUNNER_TEMP/pool-key"
gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n "$key_artifact" -D "$RUNNER_TEMP/pool-key"
[[ -s "$RUNNER_TEMP/pool-key/pool-id.pub" ]] || { echo "::error::[pool] coordinator public key is missing"; exit 1; }

NODE="$node" timeout 300 "$(dirname "$0")/worker.sh" "$RUNNER_TEMP/pool-key/pool-id.pub"
echo "ready=true" >> "$GITHUB_OUTPUT"
