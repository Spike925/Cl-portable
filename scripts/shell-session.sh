#!/usr/bin/env bash
# Manual mode: everything is prepared, nothing is built. Open SSH and wait for the user.
set -euo pipefail
source "$(dirname "$0")/env.sh"
END=$(( JOB_START + 330 * 60 ))   # leaves time to upload before the 355 min job limit
rm -f /tmp/ci-stop

sudo apt-get install -y -qq tmux >/dev/null

# Give the SSH shell the same settings the workflow steps have.
{
  for v in ROM_ROOT SRC REPO_DIR DEVICE ROM_VERSION BUILD_FLAVOR LUNCH_TARGET BUILD_TARGET \
           BUILD_USERNAME BUILD_HOSTNAME STAGE CC_WRAPPER CXX_WRAPPER BUILD_JOBS DISTCC_ACTIVE \
           DISTCC_HOSTS NINJA_HIGHMEM_NUM_JOBS TZ LC_ALL SKIP_ABI_CHECKS USE_CCACHE; do
    [[ -z "${!v:-}" ]] || printf 'export %s=%q\n' "$v" "${!v}"
  done
  printf 'export ROM_END=%q\n' "$END"
} > "$HOME/.rom-env"
printf '\nsource ~/.rom-env && cd "$SRC"\n' >> "$HOME/.bashrc"

sudo tee /usr/local/bin/rom >/dev/null <<'ROM'
#!/usr/bin/env bash
source /home/runner/.rom-env
case "${1:-}" in
  build) bash "$REPO_DIR/scripts/build-stage.sh" $(( ROM_END - 300 )) 0 "${2:-$BUILD_TARGET}"
         echo "result: $(cat "$ROM_ROOT/status")" ;;
  space) df -h "$ROM_ROOT" "$SRC/out" 2>/dev/null; echo "minutes left: $(( (ROM_END - $(date +%s)) / 60 ))" ;;
  pool-off) # Back to local out/. Files already written to worker disks are lost.
         [[ -d "$ROM_ROOT/.pool-local/out" ]] || { echo "pool is not in use"; exit 0; }
         sudo pkill -9 mergerfs   # first: a stuck mount blocks every command that touches it
         sudo umount -l "$SRC/out" && rmdir "$SRC/out" && mv "$ROM_ROOT/.pool-local/out" "$SRC/out" && echo "out/ is local now" ;;
  done)  touch /tmp/ci-stop; echo "closing: a finished ROM zip will be uploaded" ;;
  *)     echo "usage: rom build [target] | rom space | rom pool-off | rom done" ;;
esac
ROM
sudo chmod 755 /usr/local/bin/rom

bash "$REPO_DIR/scripts/start-debug-ssh.sh"
IP="$(tailscale ip -4 | head -n1)"
cat <<MSG

==================== READY: nothing is building ====================
  ssh ci-debug@$IP
  sudo -u runner -i
  tmux new -A -s rom        # keeps your build alive if SSH drops
  rom build                 # or: source build/envsetup.sh; lunch $LUNCH_TARGET; m $BUILD_TARGET
  rom done                  # when finished
  Session closes in $(( (END - $(date +%s)) / 60 )) minutes.
====================================================================
MSG

while [[ ! -e /tmp/ci-stop ]] && (( $(date +%s) < END )); do sleep 15; done

status=shell
# A build that ran but did not finish is saved, so the Build workflow can resume it.
[[ -d "$SRC/out/soong" ]] && status=timeout
for zip in "$SRC/out/target/product/$DEVICE"/*.zip; do
  [[ -f "$zip" && "$zip" != *target_files* && "$zip" != *-ota-* ]] && status=done
done
echo "$status" > "$ROM_ROOT/status"
echo "[shell] session closed, status=$status"
