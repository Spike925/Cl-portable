#!/usr/bin/env bash
# scope: all
# Build a flavor-specific DerpFest product from the untouched Lineage device template.
set -euo pipefail
[[ -d vendor/derp ]] || exit 0

flavor="${BUILD_FLAVOR:-vanilla}"
product="${LUNCH_TARGET%%-*}"
dir="device/xiaomi/blossom"
template="$dir/lineage_blossom.mk"
[[ -f "$template" ]] || { echo "::error::[product] missing $template"; exit 1; }

new="$(sed "s/lineage_blossom/$product/g" "$template")"
case "$flavor" in
  vanilla)
    new="$(sed 's#^$(call inherit-product, vendor/lineage/config/common_full_phone.mk)#$(call inherit-product, vendor/derp/config/common_mobile_full.mk)\n$(call inherit-product, vendor/derp/config/telephony.mk)#' <<<"$new")"
    grep -q 'vendor/derp/config/common_mobile_full.mk' <<<"$new" || { echo "::error::[product] expected Lineage common product include was not found"; exit 1; }
    ;;
  gapps)
    new="${new//vendor\/lineage\/config\//vendor\/derp\/config\/}"
    grep -q 'vendor/derp/config/common_full_phone.mk' <<<"$new" || { echo "::error::[product] expected DerpFest GApps product include was not found"; exit 1; }
    ;;
  microg)
    new="$(sed 's#^$(call inherit-product, vendor/lineage/config/common_full_phone.mk)#$(call inherit-product, vendor/derp/config/common_mobile_full.mk)\n$(call inherit-product, vendor/derp/config/telephony.mk)#' <<<"$new")"
    grep -q 'vendor/derp/config/common_mobile_full.mk' <<<"$new" || { echo "::error::[product] expected Lineage common product include was not found"; exit 1; }
    [[ -f vendor/partner_gms/products/gms.mk ]] || { echo "::error::[product] microG source is missing"; exit 1; }
    new+=$'\n\n$(call inherit-product, vendor/partner_gms/products/gms.mk)'
    ;;
  *) echo "::error::[product] unsupported flavor '$flavor'"; exit 1 ;;
esac

products="PRODUCT_MAKEFILES := \\
    \$(LOCAL_DIR)/$product.mk

COMMON_LUNCH_CHOICES := \\
    $product-user \\
    $product-userdebug \\
    $product-eng"

write_if_changed() {
  local path="$1" contents="$2"
  if [[ "$(cat "$path" 2>/dev/null)" != "$contents" ]]; then
    printf '%s\n' "$contents" > "$path"
    echo "[product] wrote $path"
  fi
}
write_if_changed "$dir/$product.mk" "$new"
write_if_changed "$dir/AndroidProducts.mk" "$products"
echo "[product] DerpFest product $product, flavor $flavor"
