# Shared artifact helpers; use one cached artifact-list query per worker/minute.
source "$(dirname "${BASH_SOURCE[0]}")/../distcc-artifacts.sh"

wait_artifact() { # name seconds
  local end=$((SECONDS + $2))
  until artifact_exists "$1"; do (( SECONDS < end )) || return 1; sleep 180; done
}
