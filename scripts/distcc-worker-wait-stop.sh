#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/distcc-artifacts.sh"
stage="$1"
stop="$(stop_artifact_name "$stage")"
pidfile="$RUNNER_TEMP/distccd.pid"

while ! artifact_exists "$stop"; do
  sleep 180
done
if [[ -s "$pidfile" ]]; then
  kill -TERM "$(cat "$pidfile")" 2>/dev/null || true
fi
echo "[distcc] stop requested by stage coordinator"
echo "[distcc] remote compiles OK: $(grep -c COMPILE_OK "$RUNNER_TEMP/distccd.log" || true)"
