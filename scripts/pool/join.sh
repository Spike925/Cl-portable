#!/usr/bin/env bash
# Mount local and worker storage as the source tree before repo init/sync.
# Args: directory containing peer-* files, coordinator private key.
set -euo pipefail
source "$(dirname "$0")/../env.sh"
peers="${1:?peer directory is required}"
key="${2:?private key is required}"
mountpoint="$SRC"
local_src="$ROM_ROOT/.pool-local/src"
mounts="$RUNNER_TEMP/pool-branches"
branches="$local_src"
mounted=()

restore_local() {
  if mountpoint -q "$mountpoint"; then sudo umount -l "$mountpoint" 2>/dev/null || true; fi
  mkdir -p "$mountpoint"
  if [[ -n "$(find "$local_src" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    find "$local_src" -mindepth 1 -maxdepth 1 -exec mv -t "$mountpoint" -- {} +
  fi
}

mkdir -p "$local_src" "$mountpoint" "$mounts" "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
if ! sudo apt-get update -qq || ! sudo apt-get install -y -qq --no-install-recommends sshfs mergerfs >/dev/null; then
  echo "::warning::[pool] could not install storage tools; using the local workspace"
  restore_local
  exit 0
fi
if ! grep -qx user_allow_other /etc/fuse.conf && ! echo user_allow_other | sudo tee -a /etc/fuse.conf >/dev/null; then
  echo "::warning::[pool] could not enable FUSE sharing; using the local workspace"
  restore_local
  exit 0
fi

# Preserve anything created locally before this step; normally $SRC is empty.
if [[ -n "$(find "$mountpoint" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
  find "$mountpoint" -mindepth 1 -maxdepth 1 -exec mv -t "$local_src" -- {} +
fi

for file in "$peers"/peer-*; do
  [[ -f "$file" ]] || continue
  read -r ip key_type host_key < "$file" || continue
  [[ "$ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
  [[ "$key_type" == ssh-ed25519 && -n "$host_key" ]] || continue
  node="${file##*-}"
  target="$mounts/$node"
  mkdir -p "$target"
  printf '%s %s %s\n' "$ip" "$key_type" "$host_key" >> "$HOME/.ssh/known_hosts"
  if timeout 60 sshfs "runner@$ip:/mnt/pool" "$target" \
      -o "IdentityFile=$key,StrictHostKeyChecking=yes,ConnectTimeout=20,reconnect,ServerAliveInterval=15,ServerAliveCountMax=4,allow_other,Compression=no" \
      && mountpoint -q "$target"; then
    branches+=":$target"
    mounted+=("$target")
    echo "[pool] mounted worker $node ($ip)"
  else
    echo "::warning::[pool] could not mount worker $node ($ip)"
    sudo umount -l "$target" 2>/dev/null || true
  fi
done

if (( ${#mounted[@]} == 0 )); then
  echo "::warning::[pool] no worker disks mounted; using the local workspace"
  restore_local
  exit 0
fi

if ! timeout 60 sudo mergerfs -o \
    "allow_other,use_ino,category.create=mfs,minfreespace=8G,moveonenospc=true,cache.files=partial,dropcacheonclose=true" \
    "$branches" "$mountpoint"; then
  echo "::warning::[pool] mergerfs could not mount; using the local workspace"
  restore_local
  for target in "${mounted[@]}"; do sudo umount -l "$target" 2>/dev/null || true; done
  exit 0
fi

if ! timeout 60 bash -c 'probe="$1/.pool-probe-$$"; : > "$probe" && rm -f "$probe"' _ "$mountpoint"; then
  echo "::warning::[pool] shared workspace write probe failed; reverting to local storage"
  restore_local
  for target in "${mounted[@]}"; do sudo umount -l "$target" 2>/dev/null || true; done
  exit 0
fi

echo "POOL_STORAGE_ACTIVE=1" >> "$GITHUB_ENV"
echo "[pool] source workspace spans local storage and ${#mounted[@]} worker disks"
df -h "$mountpoint"
