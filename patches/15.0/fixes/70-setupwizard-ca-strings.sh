#!/usr/bin/env bash
# scope: all
# Upstream values-ca/strings.xml leaves update_recovery_warning unclosed.
set -euo pipefail
f=packages/apps/SetupWizard/res/values-ca/strings.xml
[[ -f "$f" ]] || exit 0
sed -i '/name="update_recovery_warning"/{/<\/string>/!s|$|</string>|}' "$f"
