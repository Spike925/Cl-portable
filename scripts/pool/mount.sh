#!/usr/bin/env bash
# Merge local disk and the workers' directories. Args: peers dir, private key, mountpoint.
set -euo pipefail
peers="$1" key="$2" mp="$3"
sudo apt-get update -qq && sudo apt-get install -y -qq sshfs mergerfs >/dev/null
grep -qx user_allow_other /etc/fuse.conf || echo user_allow_other | sudo tee -a /etc/fuse.conf >/dev/null
base="$RUNNER_TEMP/branches"; mkdir -p "$base/local" "$mp" ~/.ssh
branches="$base/local"
for f in "$peers"/peer-*; do
  [[ -f "$f" ]] || continue
  read -r ip type hostkey < "$f"
  n="${f##*-}"
  echo "$ip $type $hostkey" >> ~/.ssh/known_hosts
  mkdir -p "$base/$n"
  if sshfs "runner@$ip:/mnt/pool" "$base/$n" -o "IdentityFile=$key,StrictHostKeyChecking=yes,ConnectTimeout=20,reconnect,ServerAliveInterval=15,allow_other"; then
    branches+=":$base/$n"
  else
    echo "::warning::could not mount worker $n ($ip)"
  fi
done
sudo mergerfs -o "allow_other,category.create=mfs,cache.files=partial,moveonenospc=true,minfreespace=3G" "$branches" "$mp"
df -h "$mp"
