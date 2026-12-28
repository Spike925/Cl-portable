#!/usr/bin/env bash
# Worker side: offer /mnt/pool to the main runner over SSH. Args: stage, node.
set -euo pipefail
source "$(dirname "$0")/common.sh"
wait_artifact "pool-key-stage-$1" 300 || { echo "::warning::[pool] no key from the main runner"; exit 0; }
gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n "pool-key-stage-$1" -D "$RUNNER_TEMP/pool-key"
NODE="$2" timeout 300 "$(dirname "$0")/worker.sh" "$RUNNER_TEMP/pool-key/id.pub"
echo "ready=true" >> "$GITHUB_OUTPUT"
