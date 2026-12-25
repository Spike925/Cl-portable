#!/usr/bin/env bash
# Optional remote build execution (BuildBuddy). Sourced by build-stage.sh.
# Delete this file and revert the commit that added it to remove the feature.
#
# The API key is written only to a config file outside out/. It must never stay in
# the environment (Soong logs the environment) or reach a log that gets uploaded
# (reproxy logs its flags, so its logs are kept outside out/ too).

_rbe_key="${RBE_API_KEY:-}"
unset RBE_API_KEY

rbe_setup() {
  local dir="prebuilts/remoteexecution-client/live" t
  if [[ -z "$_rbe_key" ]]; then
    echo "[rbe] off"
    return 0
  fi
  if [[ ! -x "$dir/bootstrap" || ! -x "$dir/reproxy" || ! -x "$dir/rewrapper" ]]; then
    echo "::warning::[rbe] reclient not found in $dir, building locally"
    _rbe_key=""
    return 0
  fi

  export RBE_cfg="$ROM_ROOT/rbe.cfg"
  (umask 077; printf 'remote_headers=x-buildbuddy-api-key=%s\n' "$_rbe_key" > "$RBE_cfg")
  _rbe_key=""

  export RBE_DIR="$dir"
  export RBE_service="${RBE_SERVICE:-remote.buildbuddy.io:443}"
  export RBE_service_no_auth=true
  export RBE_use_rpc_credentials=false
  export RBE_use_unified_downloads=true
  export RBE_use_unified_uploads=true
  export RBE_proxy_log_dir="$ROM_ROOT/rbe-logs"
  export RBE_log_dir="$ROM_ROOT/rbe-logs"
  export RBE_output_dir="$ROM_ROOT/rbe-logs"
  mkdir -p "$RBE_proxy_log_dir"

  export USE_RBE=1
  export NINJA_REMOTE_NUM_JOBS="${NINJA_REMOTE_NUM_JOBS:-128}"
  for t in CXX JAVAC R8 D8; do
    export "RBE_${t}=1" "RBE_${t}_EXEC_STRATEGY=remote_local_fallback"
  done
  export RBE_JAVA_POOL=default
  echo "[rbe] on: $RBE_service, $NINJA_REMOTE_NUM_JOBS remote jobs"
}

rbe_cleanup() {
  _rbe_key=""
  if [[ -n "${RBE_cfg:-}" ]]; then
    rm -f "$RBE_cfg"
    rm -rf "$ROM_ROOT/rbe-logs"
  fi
}
