#!/usr/bin/env bash
# Share a directory over SSH (SFTP) with the main runner only. Arg: main's public key file.
set -euo pipefail
sudo apt-get update -qq && sudo apt-get install -y -qq openssh-server >/dev/null
mkdir -p ~/.ssh && chmod 700 ~/.ssh
printf 'restrict %s\n' "$(cat "$1")" >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
# sshd refuses keys when the home directory is writable by others.
chmod go-w "$HOME"
sudo ssh-keygen -A
sudo systemctl restart ssh
sudo mkdir -p /mnt/pool && sudo chown "$USER" /mnt/pool
mkdir -p "$RUNNER_TEMP/peer"
printf '%s %s\n' "$(tailscale ip -4 | head -1)" "$(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)" > "$RUNNER_TEMP/peer/peer-$NODE"
df -h /mnt/pool
