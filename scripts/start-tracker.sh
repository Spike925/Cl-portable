#!/usr/bin/env bash
# Shell sessions: keep AOSP Tracker running in the background, so it messages
# Telegram whenever a build starts, whether by rom build, rbe_auto or m.
set -uo pipefail
dir="${AOSP_TRACKER_DIR:-}"
config="${TRACKER_CONFIG:-/etc/aosp_bot/config.json}"
log="${RUNNER_TEMP:-/tmp}/aosp-tracker-shell.log"
if [[ -z "${TELEGRAM_BOT_TOKEN:-}" || -z "${TELEGRAM_CHAT_ID:-}" || ! -x "$dir/bin/aosp-tracker" ]]; then
  echo "::warning::[aosp-tracker] tracker or Telegram secrets unavailable; no Telegram updates"
  exit 0
fi
sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" "$(dirname "$config")" || exit 0
( umask 077; python3 - "$config" <<'PY'
import json, os, sys
chat = os.environ["TELEGRAM_CHAT_ID"]
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"bot_token": os.environ["TELEGRAM_BOT_TOKEN"], "default_chat_id": chat,
               "group_chat_id": chat, "server_name": "GitHub Actions ROM shell",
               "poll_interval": 5.0, "update_interval": 10.0,
               "listen_for_commands": False, "enable_api": False}, stream)
PY
) || exit 0
PYTHONPATH="$dir${PYTHONPATH:+:$PYTHONPATH}" \
  nohup python3 "$(dirname "$0")/aosp-tracker-stage.py" > "$log" 2>&1 < /dev/null &
pid=$!
sleep 3
if kill -0 "$pid" 2>/dev/null; then
  echo "[aosp-tracker] watching for builds"
else
  echo "::warning::[aosp-tracker] did not start"; tail -n 20 "$log"
fi
