#!/usr/bin/env bash
# Main runner: make $SRC/out one folder over the local disk and the workers' disks.
# Local disk is used first; files spill to workers only when it has under 15 GB free.
# Any failure leaves the normal local out/ in place. Args: peers dir, private key.
set -euo pipefail
source "$(dirname "$0")/../env.sh"
peers="$1" key="$2" base="$RUNNER_TEMP/branches" local_out="$ROM_ROOT/out-local" remotes=""
compgen -G "$peers/peer-*" >/dev/null || { echo "::warning::[pool] no storage workers; using local disk"; exit 0; }
sudo apt-get update -qq && sudo apt-get install -y -qq sshfs mergerfs >/dev/null
grep -qx user_allow_other /etc/fuse.conf || echo user_allow_other | sudo tee -a /etc/fuse.conf >/dev/null
mkdir -p "$base" ~/.ssh
for f in "$peers"/peer-*; do
  read -r ip type hostkey < "$f"; n="${f##*-}"
  echo "$ip $type $hostkey" >> ~/.ssh/known_hosts
  mkdir -p "$base/$n"
  if timeout 60 sshfs "runner@$ip:/mnt/pool" "$base/$n" -o "IdentityFile=$key,StrictHostKeyChecking=yes,ConnectTimeout=20,reconnect,ServerAliveInterval=15,ServerAliveCountMax=4,allow_other,Compression=no"; then
    remotes+=":$base/$n"
  else
    echo "::warning::[pool] could not mount worker $n"
  fi
done
[[ -n "$remotes" ]] || { echo "::warning::[pool] no worker disk mounted; using local disk"; exit 0; }
if [[ -d "$SRC/out" ]]; then mv "$SRC/out" "$local_out"; else mkdir -p "$local_out"; fi
mkdir "$SRC/out"
restore() {
  sudo umount -l "$SRC/out" 2>/dev/null || true
  rmdir "$SRC/out" && mv "$local_out" "$SRC/out"
  echo "::warning::[pool] merge failed; using local disk"
}
if ! sudo timeout 60 mergerfs -o "allow_other,category.create=ff,moveonenospc=true,minfreespace=15G,cache.files=partial,dropcacheonclose=true" "$local_out$remotes" "$SRC/out" \
  || ! timeout 60 bash -c "cd '$SRC/out' && rm -f .pool-fifo && mkfifo .pool-fifo && rm .pool-fifo && echo ok > .pool-check && rm .pool-check"; then
  restore; exit 0
fi
echo "[pool] out/ now spans this runner and the workers:"
timeout 60 df -h "$SRC/out" || true
