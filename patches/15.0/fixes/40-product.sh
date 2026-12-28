#!/usr/bin/env bash
# scope: all
# Generate a Lineage product from lineage_blossom.mk without editing the
# device tree's template. Flavor imports affect only the generated makefile.
set -euo pipefail
[[ -d vendor/lineage && ! -d vendor/derp ]] || exit 0

flavor="${BUILD_FLAVOR:-vanilla}"
product="${LUNCH_TARGET%%-*}"
dir="device/xiaomi/blossom"
template="$dir/lineage_blossom.mk"
[[ -f "$template" ]] || { echo "::error::[product] missing $template"; exit 1; }

new="$(sed "s/lineage_blossom/$product/g" "$template")"
extra=""
case "$flavor" in
  vanilla) ;;
  gapps) extra="vendor/gapps/arm64/arm64-vendor.mk" ;;
  microg) extra="vendor/partner_gms/products/gms.mk" ;;
  *) echo "::error::[product] unsupported flavor '$flavor'"; exit 1 ;;
esac
if [[ -n "$extra" ]]; then
  [[ -f "$extra" ]] || { echo "::error::[product] $flavor source is missing: $extra"; exit 1; }
  new+=$'\n\n'"$(printf '$(call inherit-product, %s)' "$extra")"
fi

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
echo "[product] Lineage product $product, flavor $flavor"
