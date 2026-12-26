#!/usr/bin/env bash
# Run a build stage. With DEBUG_TERMINAL=true, a failed build pauses for a fix over SSH.
# Usage: build-with-retry.sh <deadline_epoch> <resumed> <target>
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
build="${BUILD_CMD:-$here/run-tracked-build-stage.sh}"
status="${ROM_ROOT:-/home/runner/rom}/status"
ctl="${CTL_DIR:-/tmp}"
poll="${POLL_SECONDS:-15}"
deadline="$1" resumed="$2" target="$3"

notify() {
  [[ -n "${TELEGRAM_BOT_TOKEN:-}" && -n "${TELEGRAM_CHAT_ID:-}" ]] || return 0
  # -K - keeps the token out of the process list, which the SSH user can read.
  printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$TELEGRAM_BOT_TOKEN" |
    curl -sS -m 20 -K - --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" \
      --data-urlencode "text=$1" >/dev/null 2>&1 || true
}

sudo rm -f "$ctl/ci-retry" "$ctl/ci-stop"
while :; do
  "$build" "$deadline" "$resumed" "$target"
  [[ "${DEBUG_TERMINAL:-false}" == true && "$(cat "$status" 2>/dev/null)" == failed ]] || break
  # Leave 15 minutes for one more build attempt and for saving out/.
  limit=$(( deadline - 900 ))
  echo "::warning::Build failed. Paused for a fix over SSH: touch $ctl/ci-retry or $ctl/ci-stop"
  notify "Stage ${STAGE:-?} build failed. SSH in, fix, then: touch $ctl/ci-retry"
  while [[ ! -e "$ctl/ci-retry" && ! -e "$ctl/ci-stop" ]] && (( $(date +%s) < limit )); do
    sleep "$poll"
  done
  if [[ -e "$ctl/ci-stop" ]]; then
    break                              # stays "failed"
  elif [[ -e "$ctl/ci-retry" ]]; then
    sudo rm -f "$ctl/ci-retry"
    resumed=0                          # do not reset mtimes, or edits are ignored
  else
    echo timeout > "$status"           # hand over to the next stage instead of failing
    break
  fi
done
exit 0
