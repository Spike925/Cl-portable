#!/usr/bin/env bash
# scope: all
# Build the product makefile for the chosen ROM (from LUNCH_TARGET) and flavor
# (vanilla | gapps | microg), and point AndroidProducts.mk at it.
set -euo pipefail
lunch="${LUNCH_TARGET:?}"; product="${lunch%%-*}"; flavor="${BUILD_FLAVOR:-vanilla}"
dir=device/xiaomi/blossom
[[ -f "$dir/lineage_blossom.mk" ]] || exit 0
# Keep the untouched device file as the template, so switching flavor never stacks edits.
[[ -f "$dir/lineage_blossom.mk.orig" ]] || cp "$dir/lineage_blossom.mk" "$dir/lineage_blossom.mk.orig"
new="$(sed "s/lineage_blossom/$product/g" "$dir/lineage_blossom.mk.orig")"
extra=""
if [[ -d vendor/derp ]]; then
  # DerpFest's common_full_phone.mk always adds GApps and the Pixel framework.
  [[ "$flavor" != microg ]] || { echo "::error::[product] microg is not set up for DerpFest" >&2; exit 1; }
  if [[ "$flavor" == vanilla ]]; then
    new="$(sed 's#^\$(call inherit-product, vendor/lineage/config/common_full_phone.mk)#$(call inherit-product, vendor/derp/config/common_mobile_full.mk)\n$(call inherit-product, vendor/derp/config/telephony.mk)#' <<<"$new")"
  else
    new="${new//vendor\/lineage\/config\//vendor/derp/config/}"
  fi
else
  case "$flavor" in
    gapps) extra='$(call inherit-product, vendor/gapps/arm64/arm64-vendor.mk)' ;;
    microg) extra='$(call inherit-product, vendor/partner_gms/products/gms.mk)' ;;
  esac
fi
if [[ -n "$extra" ]]; then
  [[ -f "$(sed 's/.*, \(.*\))/\1/' <<<"$extra")" ]] || { echo "::error::[product] $flavor files are missing from the source" >&2; exit 1; }
  new+=$'\n\n'"# $flavor"$'\n'"$extra"
fi
products="PRODUCT_MAKEFILES := \\
    \$(LOCAL_DIR)/$product.mk

COMMON_LUNCH_CHOICES := \\
    $product-user \\
    $product-userdebug \\
    $product-eng"
# Write only on change, so resumed stages keep the old timestamps.
write() { if [[ "$(cat "$1" 2>/dev/null)" != "$2" ]]; then printf '%s\n' "$2" > "$1"; echo "[fix] wrote $1"; fi; }
write "$dir/$product.mk" "$new"
write "$dir/AndroidProducts.mk" "$products"
echo "[product] $product, flavor $flavor"
