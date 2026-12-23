#!/usr/bin/env bash
# Shared build configuration. Override these through workflow inputs or env vars.
set -o allexport

export ROM_ROOT="${ROM_ROOT:-/home/runner/rom}"
export SRC="${SRC:-${ROM_ROOT}/src}"
export REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

export ROM_VERSION="${ROM_VERSION:-15.0}"
export DEVICE="${DEVICE:-blossom}"

# ============================ EDIT FOR YOUR ROM ============================
ROM_NAME="EvolutionX"
ROM_MANIFEST_URL="https://github.com/Evolution-X/manifest"
ROM_BRANCH="udc"
ROM_PRODUCT="lineage_blossom"
ROM_LUNCH_TARGET="lineage_blossom-ap2a-userdebug"
ROM_BUILD_TARGET="evolution"
ROM_RELEASE_PREFIX="evolutionx-android14-blossom"
ROM_VENDOR_DIR="vendor/lineage"
ROM_BUILD_USERNAME="Spike925"
ROM_BUILD_HOSTNAME="blossom-ci"
ROM_ROOMSERVICE=""
ROM_KEYS_REPO=""
ROM_KEYS_DIR="vendor/lineage-priv/keys"
ROM_EXPORTS=""
# ===========================================================================

export ROM_NAME ROM_RELEASE_PREFIX ROM_ROOMSERVICE ROM_VENDOR_DIR ROM_KEYS_REPO ROM_KEYS_DIR
# Build flavor: vanilla | microg | gms (workflow input). buildflags.txt maps it to the
# ROM's variables and may set LUNCH_TARGET / BUILD_TARGET (workflow inputs win).
export BUILD_FLAVOR="${BUILD_FLAVOR:-vanilla}"
source "${REPO_DIR}/scripts/buildflags.sh" || return 1
export MANIFEST_URL="${MANIFEST_URL:-$ROM_MANIFEST_URL}"
export MANIFEST_BRANCH="${MANIFEST_BRANCH:-$ROM_BRANCH}"
export LUNCH_TARGET="${LUNCH_TARGET:-$ROM_LUNCH_TARGET}"
export BUILD_TARGET="${BUILD_TARGET:-$ROM_BUILD_TARGET}"
export VARIANT="${VARIANT:-userdebug}"
# Extra per-ROM exports, e.g. BLISS_BUILD_VARIANT=vanilla (a caller's value wins).
for kv in ${ROM_EXPORTS:-}; do
  k="${kv%%=*}"; v="${kv#*=}"
  [[ -n "${!k:-}" ]] || export "$k=$v"
done

export BUILD_USERNAME="${BUILD_USERNAME:-$ROM_BUILD_USERNAME}"
export BUILD_HOSTNAME="${BUILD_HOSTNAME:-$ROM_BUILD_HOSTNAME}"
export TZ=UTC
export LC_ALL=C.UTF-8
export USE_CCACHE=0
export SKIP_ABI_CHECKS=true
export PATH="${HOME}/bin:${PATH}"

ROM_SF_DIR="myrom"   # SourceForge folder: /home/frs/project/$SF_PROJECT/$ROM_SF_DIR/<YYYYMMDD>/
SF_PROJECT="xiaomiblossom"
export ROM_SF_DIR SF_PROJECT

set +o allexport
