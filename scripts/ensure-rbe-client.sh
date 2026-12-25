#!/usr/bin/env bash
# Supply AOSP's reclient prebuilts when the ROM manifest omitted them.
# Usage: ensure-rbe-client.sh <Android major version 13-17>
set -euo pipefail

ANDROID_MAJOR="${1:-}"
if [[ ! "$ANDROID_MAJOR" =~ ^(13|14|15|16|17)$ ]]; then
  echo "::warning::[rbe] cannot choose reclient: Android version is not 13-17 (got '${ANDROID_MAJOR:-unknown}')" >&2
  exit 1
fi

DEST="${SRC:?SRC must point to the synced Android source}/prebuilts/remoteexecution-client"
if [[ -x "$DEST/live/bootstrap" && -x "$DEST/live/reproxy" && -x "$DEST/live/rewrapper" ]]; then
  echo "[rbe] found reclient in $DEST/live"
  exit 0
fi

URL="https://android.googlesource.com/platform/prebuilts/remoteexecution-client"
if [[ -n "${RBE_CLIENT_REF:-}" ]]; then
  TAG="${RBE_CLIENT_REF#refs/tags/}"
else
  TAGS="$(git ls-remote --tags --refs "$URL" \
    "refs/tags/android-platform-${ANDROID_MAJOR}.0.0_r*" \
    "refs/tags/android-${ANDROID_MAJOR}.0.0_r*" 2>/dev/null || true)"
  TAG="$(printf '%s\n' "$TAGS" | awk '{sub("refs/tags/", "", $2); print $2}' | sort -V | tail -n 1)"
fi

if [[ -z "$TAG" || ! "$TAG" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "::warning::[rbe] no usable AOSP reclient tag found for Android $ANDROID_MAJOR" >&2
  exit 1
fi

TMP="$(mktemp -d "${RUNNER_TEMP:-/tmp}/rbe-client.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
echo "[rbe] fetching AOSP reclient tag $TAG for Android $ANDROID_MAJOR"
if ! git clone -q --depth 1 --branch "$TAG" "$URL" "$TMP/client"; then
  echo "::warning::[rbe] could not fetch AOSP reclient tag $TAG" >&2
  exit 1
fi

for tool in bootstrap reproxy rewrapper; do
  if [[ ! -x "$TMP/client/live/$tool" ]]; then
    echo "::warning::[rbe] AOSP tag $TAG is missing executable live/$tool" >&2
    exit 1
  fi
done

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
mv "$TMP/client" "$DEST"
echo "[rbe] installed AOSP reclient at $DEST/live"
