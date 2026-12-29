#!/usr/bin/env bash
# Keep a storage worker alive until its coordinator has finished using the pool.
set -euo pipefail
source "$(dirname "$0")/common.sh"
stage="${1:?stage is required}"
stop="pool-stop-stage-$stage"

while ! artifact_exists "$stop"; do sleep 180; done
echo "[pool] coordinator stop requested"
