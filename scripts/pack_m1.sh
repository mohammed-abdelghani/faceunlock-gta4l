#!/usr/bin/env bash
# Pack the M1 module zip (app + permissions + settings overlay).
#
# Usage: pack_m1.sh <dir with FaceUnlock.apk and FaceUnlockSettingsOverlay.apk> <output zip>
set -euo pipefail
IN=$(realpath "$1"); ZIP=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
M=$ROOT/module/m1

[[ -f $IN/FaceUnlock.apk && -f $IN/FaceUnlockSettingsOverlay.apk ]] \
    || { echo "need FaceUnlock.apk and FaceUnlockSettingsOverlay.apk in $IN" >&2; exit 1; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp -r "$M"/. "$T"/
rm -f "$T"/system/priv-app/FaceUnlock/.keep "$T"/product/overlay/.keep
cp "$IN/FaceUnlock.apk" "$T/system/priv-app/FaceUnlock/"
cp "$IN/FaceUnlockSettingsOverlay.apk" "$T/product/overlay/"

if grep -rl $'\r' "$T" --include='*.sh' --include='*.prop' | grep .; then
    echo "CRLF found in module scripts" >&2; exit 1
fi
rm -f "$ZIP"
(cd "$T" && find . -exec touch -d '2026-01-01 00:00:00' {} + \
    && zip -q -X -r "$ZIP" module.prop customize.sh service.sh system product)
unzip -l "$ZIP"
sha256sum "$ZIP"
echo "OK: $ZIP"
