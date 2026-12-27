#!/usr/bin/env bash
# scope: all
# The device tree only defines lineage_blossom. DerpFest needs a derp_blossom product
# that inherits vendor/derp, so generate it from the LineageOS one.
set -euo pipefail
[[ -d vendor/derp ]] || exit 0
cd device/xiaomi/blossom
[[ -f derp_blossom.mk ]] && exit 0
sed -e 's#vendor/lineage/config/#vendor/derp/config/#g' -e 's/lineage_blossom/derp_blossom/g' \
  lineage_blossom.mk > derp_blossom.mk
sed -i 's/lineage_blossom/derp_blossom/g' AndroidProducts.mk
echo "[fix] created derp_blossom product"
