#!/usr/bin/env bash
# Install the matching Clang tree and start a restricted, noninteractive distccd.
set -euo pipefail
source "$(dirname "$0")/env.sh"
node="$1"
archive="$RUNNER_TEMP/distcc-bundle/distcc-toolchain.tar.zst"
[[ -s "$archive" ]] || { echo "ready=false" >> "$GITHUB_OUTPUT"; exit 0; }

sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends distcc zstd >/dev/null
mkdir -p "$SRC"
tar --zstd -xf "$archive" -C "$SRC"
coordinator_ip="$(cat "$SRC/distcc-coordinator-ip")"
rm -f "$SRC/distcc-coordinator-ip"
worker_ip="$(tailscale ip -4 2>/dev/null | head -n1)"
[[ "$coordinator_ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::[distcc] invalid coordinator address"; exit 1; }
[[ "$worker_ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::[distcc] worker has no Tailscale address"; exit 1; }

slots=$(( $(nproc) + 1 ))
(( slots > 6 )) && slots=6
pidfile="$RUNNER_TEMP/distccd.pid"
logfile="$RUNNER_TEMP/distccd.log"
cd "$SRC"
# distccd chdirs to TMPDIR, so the relative prebuilts/... compiler path resolves.
# --enable-tcp-insecure lifts the compiler whitelist; --allow still limits clients.
TMPDIR="$SRC" distccd --daemon --listen "$worker_ip" --allow "$coordinator_ip/32" \
  --enable-tcp-insecure \
  --port 3632 --jobs "$slots" --pid-file "$pidfile" --log-file "$logfile"
for _ in $(seq 1 30); do
  if [[ -s "$pidfile" ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null; then break; fi
  sleep 1
done
[[ -s "$pidfile" ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null || {
  cat "$logfile" 2>/dev/null || true
  echo "::error::[distcc] daemon did not start"
  exit 1
}

peer_file="$RUNNER_TEMP/distcc-peer-${node}.env"
printf '%s %s\n' "$worker_ip" "$slots" > "$peer_file"
echo "ready=true" >> "$GITHUB_OUTPUT"
echo "[distcc] worker $node ready at $worker_ip with $slots slots"
