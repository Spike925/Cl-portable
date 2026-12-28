#!/usr/bin/env bash
# scope: all
# The AOSP Calendar app does not compile here (FragmentManager type mismatch in
# GeneralPreferences.kt). GApps builds replace it; the vanilla build leaves it out.
set -euo pipefail
[[ -d vendor/derp && -d packages/apps/Calendar ]] || exit 0
find packages/apps/Calendar -name Android.bp -exec mv {} {}.disabled \;
