#!/usr/bin/env bash
# Run one CI build stage with AOSP Tracker watching the local Soong process.
set -uo pipefail

REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
TRACKER_DIR="${AOSP_TRACKER_DIR:-}"
CONFIG="/etc/aosp_bot/config.json"
TRACKER_LOG="${RUNNER_TEMP:-/tmp}/aosp-tracker-stage-${STAGE:-0}.log"
TRACKER_PID=""

if [[ -z "$TRACKER_DIR" || -z "${TELEGRAM_BOT_TOKEN:-}" || -z "${TELEGRAM_CHAT_ID:-}" || ! -x "$TRACKER_DIR/bin/aosp-tracker" ]]; then
  echo "::warning::[aosp-tracker] tracker or Telegram config unavailable; running build stage without tracker"
  exec "$REPO_DIR/scripts/build-stage.sh" "$@"
fi

cleanup_tracker() {
  if [[ -n "$TRACKER_PID" ]] && kill -0 "$TRACKER_PID" 2>/dev/null; then
    kill -TERM "$TRACKER_PID" 2>/dev/null || true
    wait "$TRACKER_PID" 2>/dev/null || true
  fi
  sudo rm -f "$CONFIG" 2>/dev/null || true
}
trap cleanup_tracker EXIT INT TERM
rm -f "${ROM_ROOT:-/home/runner/rom}/status"

if ! sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" "$(dirname "$CONFIG")"; then
  echo "::warning::[aosp-tracker] could not prepare private config; running build stage without tracker"
  "$REPO_DIR/scripts/build-stage.sh" "$@"
  exit "$?"
fi

umask 077
if ! python3 - "$CONFIG" <<'PY'
import json
import os
import sys

config = {
    "bot_token": os.environ["TELEGRAM_BOT_TOKEN"],
    "default_chat_id": os.environ["TELEGRAM_CHAT_ID"],
    "group_chat_id": os.environ["TELEGRAM_CHAT_ID"],
    "server_name": f"GitHub Actions stage {os.environ.get('STAGE', '?')}",
    "poll_interval": 5.0,
    "update_interval": 10.0,
    "listen_for_commands": False,
    "enable_api": False,
}
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump(config, stream)
os.chmod(sys.argv[1], 0o600)
PY
then
  echo "::warning::[aosp-tracker] could not write private config; running build stage without tracker"
  "$REPO_DIR/scripts/build-stage.sh" "$@"
  exit "$?"
fi

PYTHONPATH="$TRACKER_DIR${PYTHONPATH:+:$PYTHONPATH}" \
  python3 "$REPO_DIR/scripts/aosp-tracker-stage.py" >"$TRACKER_LOG" 2>&1 &
TRACKER_PID=$!
sleep 2
if ! kill -0 "$TRACKER_PID" 2>/dev/null; then
  wait "$TRACKER_PID" 2>/dev/null || true
  TRACKER_PID=""
  echo "::warning::[aosp-tracker] daemon did not start; running build stage without tracker"
  tail -n 30 "$TRACKER_LOG" 2>/dev/null || true
fi

"$REPO_DIR/scripts/build-stage.sh" "$@"
BUILD_RC=$?
exit "$BUILD_RC"
