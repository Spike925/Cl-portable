#!/usr/bin/env bash
# scope: all
# Evolution X udc: the space in "9.18 EOL" breaks the ROM zip file name.
set -euo pipefail
# Evolution X only: skip on other ROMs.
grep -qs '^EVO_VERSION' vendor/lineage/config/version.mk || exit 0
f=vendor/lineage/config/version.mk
[[ -f "$f" ]] || exit 0
sed -i 's/^\(EVO_VERSION := [0-9.]*\) EOL/\1-EOL/' "$f"
grep '^EVO_VERSION' "$f"
