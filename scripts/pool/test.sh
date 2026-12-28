#!/usr/bin/env bash
# Can the merged folder do what the Android build needs, and how fast? Args: mountpoint, peers dir.
set -uo pipefail
say() { echo "$*" | tee -a "$GITHUB_STEP_SUMMARY"; }
check() { # name, command... ; every check has a time limit so a hang is reported, not waited on
  if timeout -k 5 60 "${@:2}" >/dev/null 2>&1; then say "| $1 | ok |"
  else rc=$?; say "| $1 | **$([[ $rc == 124 || $rc == 137 ]] && echo "TIMED OUT" || echo FAILED)** |"; fi
}
speed() { # name, file
  local out; out="$(timeout -k 5 90 dd if=/dev/zero of="$2" bs=1M count=100 conv=fsync 2>&1)" \
    && say "| $1 | ${out##*, } |" || say "| $1 | **FAILED or over 90 s** |"
  timeout 30 rm -f "$2"
}
say "### Pooled storage test"
for f in "$2"/peer-*; do
  read -r ip _ < "$f"
  say "Network to ${f##*/}: $(timeout 30 tailscale ping --c 10 "$ip" 2>&1 | tail -1)"
done
say "$(timeout 60 df -h --output=size,avail "$1" | tail -1) (total, free)"
say "| Test | Result |"; say "|---|---|"
speed "speed: local disk" "$RUNNER_TEMP/speed"
for b in "$RUNNER_TEMP"/branches/[0-9]*; do speed "speed: worker ${b##*/} directly" "$b/speed"; done
speed "speed: merged folder" "$1/speed"
cd "$RUNNER_TEMP" || exit 1
t="$1/t"; timeout 30 mkdir -p "$t"
check "100 small files" bash -c "cd '$t' && for i in \$(seq 100); do echo x > s\$i; done"
check "symlink" ln -s s1 "$t/sym"
check "hard link" ln "$t/s1" "$t/hard"
check "named pipe (fifo)" mkfifo "$t/pipe"
check "unix socket" python3 -c "import os,socket; os.chdir('$t'); socket.socket(socket.AF_UNIX).bind('sock')"
check "run a program" bash -c "cp /bin/true '$t/p' && '$t/p'"
check "shared memory map" python3 -c "import mmap; f=open('$t/m','w+b'); f.truncate(4096); m=mmap.mmap(f.fileno(),4096); m[0]=1; m.flush()"
check "file lock" flock -n "$t/lockfile" true
timeout 60 rm -rf "$t"
exit 0
