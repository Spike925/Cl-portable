#!/usr/bin/env bash
# Wait for the main runner to publish the compiler bundle, but leave promptly if
# the build has already ended.
set -euo pipefail
source "$(dirname "$0")/distcc-artifacts.sh"
stage="$1"
pool_storage="${2:-0}"
deadline=$(( $(date +%s) + ${DISTCC_WAIT_BUNDLE_SECONDS:-19800} ))
bundle="$(toolchain_artifact_name "$stage")"
stop="$(stop_artifact_name "$stage")"
pool_stop="pool-stop-stage-$stage"

while (( $(date +%s) < deadline )); do
  if artifact_exists "$stop" || { [[ "$pool_storage" == 1 ]] && artifact_exists "$pool_stop"; }; then
    echo "ready=false" >> "$GITHUB_OUTPUT"
    echo "[distcc] build ended before a worker bundle was needed"
    exit 0
  fi
  if artifact_exists "$bundle"; then
    echo "ready=true" >> "$GITHUB_OUTPUT"
    echo "[distcc] toolchain bundle is available"
    exit 0
  fi
  sleep 180
done

echo "ready=false" >> "$GITHUB_OUTPUT"
echo "::warning::[distcc] timed out waiting for the Clang bundle"
