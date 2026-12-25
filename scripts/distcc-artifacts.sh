#!/usr/bin/env bash
# Helpers for artifact-based coordination between short-lived GitHub runners.
set -euo pipefail

artifact_exists() {
  local wanted="$1" names
  names="$(gh api --paginate \
    "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/artifacts" \
    --jq '.artifacts[] | select(.expired == false) | .name' 2>/dev/null || true)"
  grep -Fxq -- "$wanted" <<<"$names"
}

stop_artifact_name() {
  printf 'distcc-stop-stage-%s' "$1"
}

toolchain_artifact_name() {
  printf 'distcc-toolchain-stage-%s' "$1"
}

peer_artifact_name() {
  printf 'distcc-peer-stage-%s-node-%s' "$1" "$2"
}
