# Shared helpers: artifacts are how the runners find each other.
artifact_exists() {
  [[ "$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts?per_page=100" \
    --jq "[.artifacts[]|select(.name==\"$1\")]|length" 2>/dev/null)" =~ ^[1-9] ]]
}
wait_artifact() { # name seconds
  local end=$((SECONDS + $2))
  until artifact_exists "$1"; do (( SECONDS < end )) || return 1; sleep 10; done
}
