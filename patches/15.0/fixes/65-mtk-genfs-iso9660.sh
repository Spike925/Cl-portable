#!/usr/bin/env bash
# scope: all
# The platform policy already labels iso9660; the MediaTek duplicate breaks checkpolicy.
set -euo pipefail
f=device/mediatek/sepolicy_vndr/basic/non_plat/genfs_contexts
[[ -f "$f" ]] || exit 0
sed -i '/^genfscon iso9660 /d' "$f"
