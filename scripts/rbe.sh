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
  if [[ "${DISTCC_ACTIVE:-0}" == 1 ]]; then
    # Android's core/rbe.mk appends rewrapper after CC_WRAPPER whenever USE_RBE
    # is enabled. That would send rewrapper itself to distccd, so let distcc own
    # all C/C++ commands for this run and use local execution for the other tools.
    _rbe_key=""
    unset USE_RBE
    echo "[rbe] off for this build: distributed distcc pool owns C/C++ compilation"
    return 0
  fi
  local dir="prebuilts/remoteexecution-client/live" t
  if [[ -z "$_rbe_key" ]]; then
    echo "[rbe] off"
    return 0
  fi
  if [[ ! -x "$dir/bootstrap" || ! -x "$dir/reproxy" || ! -x "$dir/rewrapper" ]]; then
    local android_version="${RBE_ANDROID_VERSION:-${PLATFORM_VERSION:-}}" android_sdk=""
    if [[ ! "$android_version" =~ ^(13|14|15|16|17)(\.|$) ]] && declare -F get_build_var >/dev/null; then
      android_version="$(get_build_var PLATFORM_VERSION 2>/dev/null || true)"
      if [[ ! "$android_version" =~ ^(13|14|15|16|17)(\.|$) ]]; then
        android_sdk="$(get_build_var PLATFORM_SDK_VERSION 2>/dev/null || true)"
        case "$android_sdk" in
          33) android_version=13 ;;
          34) android_version=14 ;;
          35) android_version=15 ;;
          36) android_version=16 ;;
          37) android_version=17 ;;
        esac
      fi
    fi
    android_version="${android_version%%.*}"
    if ! "$REPO_DIR/scripts/ensure-rbe-client.sh" "$android_version"; then
      echo "::warning::[rbe] reclient unavailable; building locally"
      _rbe_key=""
      return 0
    fi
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
    local metrics_file="${RBE_output_dir:-$ROM_ROOT/rbe-logs}/rbe_metrics.txt"
    local summary_file="$ROM_ROOT/diagnostics/rbe-summary.txt"
    mkdir -p "$(dirname "$summary_file")"
    if python3 "$REPO_DIR/scripts/rbe-summary.py" "$metrics_file" "$summary_file"; then
      echo "[rbe] filtered action summary:"
      cat "$summary_file"
    else
      echo "[rbe] could not create a filtered metrics summary"
    fi
    rm -f "$RBE_cfg"
    rm -rf "$ROM_ROOT/rbe-logs"
  fi
}
