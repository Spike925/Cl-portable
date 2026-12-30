#!/usr/bin/env bash
# Mount local and worker storage at $SRC/out after repo sync and pruning.
# Args: directory containing peer-* files, coordinator private key.
set -euo pipefail
source "$(dirname "$0")/../env.sh"
peers="${1:?peer directory is required}"
key="${2:?private key is required}"
mountpoint="$SRC/out"
local_out="$ROM_ROOT/.pool-local/out"
mounts="$RUNNER_TEMP/pool-branches"
mounted=()
nodes=()
ips=()
targets=()

restore_local() {
  if mountpoint -q "$mountpoint"; then sudo umount -l "$mountpoint" 2>/dev/null || true; fi
  rmdir "$mountpoint" 2>/dev/null || true
  mkdir -p "$mountpoint"
  if [[ -d "$local_out" ]] && [[ -n "$(find "$local_out" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    find "$local_out" -mindepth 1 -maxdepth 1 -exec mv -t "$mountpoint" -- {} +
  fi
}

mkdir -p "$mounts" "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
if ! sudo apt-get update -qq || ! sudo apt-get install -y -qq --no-install-recommends sshfs mergerfs attr >/dev/null; then
  echo "::warning::[pool] could not install storage tools; keeping local out/"
  exit 0
fi
if ! grep -qx user_allow_other /etc/fuse.conf && ! echo user_allow_other | sudo tee -a /etc/fuse.conf >/dev/null; then
  echo "::warning::[pool] could not enable FUSE sharing; keeping local out/"
  exit 0
fi

mkdir -p "$local_out"
if [[ -d "$mountpoint" ]] && ! mountpoint -q "$mountpoint"; then
  if [[ -n "$(find "$mountpoint" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    find "$mountpoint" -mindepth 1 -maxdepth 1 -exec mv -t "$local_out" -- {} +
  fi
  rmdir "$mountpoint" 2>/dev/null || true
fi
mkdir -p "$mountpoint"

for file in "$peers"/peer-*; do
  [[ -f "$file" ]] || continue
  read -r ip key_type host_key < "$file" || continue
  [[ "$ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
  [[ "$key_type" == ssh-ed25519 && -n "$host_key" ]] || continue
  node="${file##*-}"
  target="$mounts/$node"
  mkdir -p "$target"
  printf '%s %s %s\n' "$ip" "$key_type" "$host_key" >> "$HOME/.ssh/known_hosts"
  nodes+=("$node")
  ips+=("$ip")
  targets+=("$target")
done

mount_worker() {
  local ip="$1" target="$2" key_file="$3"
  timeout 60 sshfs "runner@$ip:/mnt/pool" "$target" \
    -o "IdentityFile=$key_file,StrictHostKeyChecking=yes,ConnectTimeout=20,reconnect,ServerAliveInterval=15,ServerAliveCountMax=4,allow_other,Compression=no"
}

# Mount in small parallel batches so 18 SSHFS handshakes don't add 18 serial
# timeout windows to the build startup.
pids=()
for i in "${!nodes[@]}"; do
  mount_worker "${ips[$i]}" "${targets[$i]}" "$key" >"$RUNNER_TEMP/pool-mount-${nodes[$i]}.log" 2>&1 &
  pids+=("$!")
  if (( ${#pids[@]} >= 6 )); then
    wait "${pids[0]}" || true
    pids=("${pids[@]:1}")
  fi
done
for pid in "${pids[@]}"; do wait "$pid" || true; done

for i in "${!nodes[@]}"; do
  if mountpoint -q "${targets[$i]}"; then
    mounted+=("${targets[$i]}")
    echo "[pool] mounted worker ${nodes[$i]} (${ips[$i]})"
  else
    echo "::warning::[pool] could not mount worker ${nodes[$i]} (${ips[$i]})"
    tail -n 20 "$RUNNER_TEMP/pool-mount-${nodes[$i]}.log" 2>/dev/null || true
    sudo umount -l "${targets[$i]}" 2>/dev/null || true
  fi
done

if (( ${#mounted[@]} == 0 )); then
  echo "::warning::[pool] no worker disks mounted; keeping local out/"
  restore_local
  exit 0
fi

if ! timeout 60 sudo mergerfs -o \
    "allow_other,use_ino,category.create=ff,minfreespace=8G,moveonenospc=true,cache.files=partial,dropcacheonclose=true" \
    "$local_out" "$mountpoint"; then
  echo "::warning::[pool] mergerfs could not mount; keeping local out/"
  restore_local
  for target in "${mounted[@]}"; do sudo umount -l "$target" 2>/dev/null || true; done
  exit 0
fi

if ! timeout 60 bash -c 'probe="$1/.pool-probe-$$"; : > "$probe" && rm -f "$probe"' _ "$mountpoint"; then
  echo "::warning::[pool] shared out/ write probe failed; reverting to local storage"
  restore_local
  for target in "${mounted[@]}"; do sudo umount -l "$target" 2>/dev/null || true; done
  exit 0
fi

echo "POOL_STORAGE_ACTIVE=1" >> "$GITHUB_ENV"
printf '%s\n' "${mounted[@]}" > "$ROM_ROOT/.pool-remotes"
nohup bash "$(dirname "$0")/overflow.sh" "$mountpoint" "$local_out" "$ROM_ROOT/.pool-remotes" \
  > "$ROM_ROOT/pool-overflow.log" 2>&1 < /dev/null &
echo "[pool] out/ is local; ${#mounted[@]} worker disks on standby until local space runs low"
df -h "$mountpoint" "${mounted[@]}"
