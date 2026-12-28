#!/usr/bin/env bash
# scope: all
# The MediaTek policy labels iso9660 and lets vold unmount it. Evolution X already labels it
# (duplicate genfscon); DerpFest has no iso9660 type at all, so the allow rule fails too.
set -euo pipefail
d=device/mediatek/sepolicy_vndr/basic/non_plat
[[ -f "$d/genfs_contexts" ]] || exit 0
# Edit only files that still need it, so resumed stages keep their timestamps.
if grep -q '^genfscon iso9660 ' "$d/genfs_contexts"; then
  sed -i '/^genfscon iso9660 /d' "$d/genfs_contexts"
fi
if ! grep -rqE '^type iso9660\b' system/sepolicy "$d" && grep -q '^allow .* iso9660:' "$d/vold.te"; then
  sed -i '/^allow .* iso9660:/d' "$d/vold.te"
  echo "[fix] removed the iso9660 rule: this ROM has no such type"
fi
