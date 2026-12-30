#!/usr/bin/env bash
# Pack the unified OTA-safe KernelSU module zip (faceunlock-gta4l.zip).
#
# Usage: pack_unified.sh <dir with FaceUnlock.apk, FaceUnlockSettingsOverlay.apk,
#                         sense-classes.dex, patcher.dex> <output zip>
set -euo pipefail
IN=$(realpath "$1")
ZIP=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
M=$ROOT/module/unified

for f in FaceUnlock.apk FaceUnlockSettingsOverlay.apk sense-classes.dex patcher.dex; do
    [[ -f $IN/$f ]] || { echo "missing required input: $IN/$f" >&2; exit 1; }
done

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp -r "$M"/. "$T"/
mkdir -p "$T/system/priv-app/FaceUnlock" \
         "$T/system/etc/permissions" \
         "$T/system/etc/default-permissions" \
         "$T/system/etc/sysconfig" \
         "$T/product/overlay" \
         "$T/patch"

cp "$ROOT/src/app-files/android.hardware.biometrics.face.xml" "$T/system/etc/permissions/"
cp "$ROOT/src/app-files/privapp_whitelist_com.android.faceunlock.xml" "$T/system/etc/permissions/"
cp "$ROOT/src/app-files/default_permissions_com.android.faceunlock.xml" "$T/system/etc/default-permissions/"
cp "$ROOT/src/app-files/hiddenapi-whitelist-com.android.faceunlock.xml" "$T/system/etc/sysconfig/"
cp "$IN/FaceUnlock.apk" "$T/system/priv-app/FaceUnlock/"
cp "$IN/FaceUnlockSettingsOverlay.apk" "$T/product/overlay/"
cp "$IN/sense-classes.dex" "$T/patch/"
cp "$IN/patcher.dex" "$T/patch/"

if grep -rl $'\r' "$T" --include='*.sh' --include='*.prop' | grep .; then
    echo "CRLF found in module scripts" >&2
    exit 1
fi

rm -f "$ZIP"
(cd "$T" && find . -exec touch -d '2026-01-01 00:00:00' {} + \
    && zip -q -X -r "$ZIP" module.prop common.sh customize.sh post-fs-data.sh post-mount.sh service.sh system.prop patch system product)
unzip -l "$ZIP"
sha256sum "$ZIP"
echo "OK: $ZIP"
