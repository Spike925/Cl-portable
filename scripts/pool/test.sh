#!/usr/bin/env bash
# Check that the merged folder can do what the Android build needs. Arg: mountpoint.
set -uo pipefail
cd "$1" || exit 1
failed=0
check() { if "${@:2}" >/dev/null 2>&1; then echo "| $1 | ok |"; else echo "| $1 | **FAILED** |"; failed=1; fi; }
{
  echo "### Pooled storage test"
  echo "Total: $(df -h --output=size . | tail -1), free: $(df -h --output=avail . | tail -1)"
  echo "| Needed by the build | Result |"; echo "|---|---|"
  mkdir -p t && cd t
  check "write 1 GB" dd if=/dev/zero of=big bs=1M count=1024 conv=fsync
  check "1000 small files" bash -c 'for i in $(seq 1000); do echo x > s$i; done'
  check "symlink" ln -s s1 sym
  check "hard link" ln s1 hard
  check "named pipe (fifo)" mkfifo pipe
  check "unix socket" python3 -c 'import socket; socket.socket(socket.AF_UNIX).bind("sock")'
  check "run a program" bash -c 'cp /bin/true p && ./p'
  check "shared memory map" python3 -c 'import mmap; f=open("m","w+b"); f.truncate(4096); m=mmap.mmap(f.fileno(),4096); m[0]=1; m.flush()'
  check "file lock" flock -n lockfile true
  cd ..; rm -rf t
} | tee -a "$GITHUB_STEP_SUMMARY"
exit 0
