#!/usr/bin/env bash
# Helpers for artifact-based coordination between short-lived GitHub runners.
set -euo pipefail

_ARTIFACT_NAMES=""
_ARTIFACT_FETCH_AT=-60
_ARTIFACT_FETCH_FAILED=0
_ARTIFACT_WARNED=0

artifact_names_refresh() {
  local now="$SECONDS" names
  if (( now - _ARTIFACT_FETCH_AT < 55 )); then
    [[ "$_ARTIFACT_FETCH_FAILED" == 0 ]]
    return
  fi

  _ARTIFACT_FETCH_AT="$now"
  if names="$(gh api --paginate \
      "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/artifacts?per_page=100" \
      --jq '.artifacts[] | select(.expired == false) | .name' 2>/dev/null)"; then
    _ARTIFACT_NAMES="$names"
    _ARTIFACT_FETCH_FAILED=0
    _ARTIFACT_WARNED=0
    return 0
  fi

  _ARTIFACT_FETCH_FAILED=1
  if (( _ARTIFACT_WARNED == 0 )); then
    echo "::warning::[artifacts] GitHub artifact listing failed; retrying after 60 seconds" >&2
    _ARTIFACT_WARNED=1
  fi
  return 1
}

artifact_names() {
  artifact_names_refresh || return 1
  printf '%s\n' "$_ARTIFACT_NAMES"
}

artifact_exists() {
  local wanted="$1"
  artifact_names_refresh || true
  grep -Fxq -- "$wanted" <<<"$_ARTIFACT_NAMES"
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
