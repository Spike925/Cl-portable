#!/usr/bin/env bash
# Build Telegram's official Local Bot API server. Usage: build-bot-api.sh <out-dir>
set -Eeuo pipefail

OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
REF="${BOT_API_REF:?set BOT_API_REF to a tdlib/telegram-bot-api commit}"
[[ -x "$OUT/telegram-bot-api" ]] && { echo "[bot-api] already built"; exit 0; }

sudo apt-get update -qq
sudo apt-get install -y -qq g++ cmake gperf make zlib1g-dev libssl-dev >/dev/null

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
git init -q "$WORK/src"
git -C "$WORK/src" remote add origin https://github.com/tdlib/telegram-bot-api.git
git -C "$WORK/src" fetch -q --depth 1 origin "$REF"
git -C "$WORK/src" checkout -q FETCH_HEAD
git -C "$WORK/src" submodule update -q --init --recursive --depth 1

cmake -S "$WORK/src" -B "$WORK/build" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$WORK/build" --target telegram-bot-api -j "$(nproc)" >"$WORK/make.log" 2>&1 ||
  { tail -50 "$WORK/make.log"; exit 1; }
install -m 755 "$WORK/build/telegram-bot-api" "$OUT/telegram-bot-api"
strip "$OUT/telegram-bot-api"
