#!/usr/bin/env bash
# scope: all
# The device tree only defines lineage_blossom. DerpFest needs a derp_blossom product.
# It is vanilla: common_full_phone.mk always adds GApps and the Pixel framework, so
# inherit common_mobile_full.mk and telephony.mk instead.
set -euo pipefail
[[ -d vendor/derp ]] || exit 0
cd device/xiaomi/blossom
new="$(sed -e 's#^\$(call inherit-product, vendor/lineage/config/common_full_phone.mk)#$(call inherit-product, vendor/derp/config/common_mobile_full.mk)\n$(call inherit-product, vendor/derp/config/telephony.mk)#' \
  -e 's/lineage_blossom/derp_blossom/g' lineage_blossom.mk)"
grep -q 'vendor/derp/config/common_mobile_full.mk' <<<"$new" || { echo "[fix] lineage_blossom.mk has an unexpected inherit line" >&2; exit 1; }
# Rewrite only on change, so resumed stages keep the old timestamp.
if [[ "$(cat derp_blossom.mk 2>/dev/null)" != "$new" ]]; then
  printf '%s\n' "$new" > derp_blossom.mk
  echo "[fix] wrote vanilla derp_blossom product"
fi
sed -i 's/lineage_blossom/derp_blossom/g' AndroidProducts.mk
