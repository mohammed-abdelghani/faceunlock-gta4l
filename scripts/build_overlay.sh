#!/usr/bin/env bash
# Build FaceUnlockSettingsOverlay.apk, the static RRO that adds the face
# enrollment entry to Settings.
#
# Usage: build_overlay.sh <base system dir> <output dir>
#   <base system dir> must contain framework/framework-res.apk.
#
# Required tools (env vars):
#   JAVA_HOME            JDK 17 (only used if a keystore must be generated)
#   BT                   Android build-tools 35 directory (aapt2, zipalign, apksigner)
#   FACEUNLOCK_KEYSTORE  PKCS12 keystore, alias faceunlock, password android.
#   PARANOIDSENSE_DIR    optional override for the upstream checkout
#
# The two education-page assets (face_education_lottie.json, face_settings.mp4)
# are not committed; they come from the pinned upstream checkout.
set -euo pipefail

SYS=$(realpath "$1")
OUT=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OVL=$ROOT/src/overlay
UP=${PARANOIDSENSE_DIR:-$ROOT/third_party/ParanoidSense}
RAW=$UP/overlay/res/raw
: "${JAVA_HOME:=/usr/lib/jvm/java-17-openjdk-amd64}" "${BT:?}"
KS=${FACEUNLOCK_KEYSTORE:?set FACEUNLOCK_KEYSTORE to the PKCS12 keystore path}
[[ -f $RAW/face_education_lottie.json && -f $RAW/face_settings.mp4 ]] \
    || { echo "missing upstream education assets in $RAW, run scripts/fetch_upstream.sh" >&2; exit 1; }
[[ -f $KS ]] || { echo "keystore not found: $KS" >&2; exit 1; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT" "$T/ores"

echo "==== aapt2 link overlay"
for f in $(find "$OVL/res" -type f -not -path "*/res/raw/*") "$RAW/face_education_lottie.json" "$RAW/face_settings.mp4"; do
    "$BT/aapt2" compile "$f" -o "$T/ores/"; done
"$BT/aapt2" link -o "$T/overlay.apk" --manifest "$OVL/AndroidManifest.xml" \
    -I "$SYS/framework/framework-res.apk" --min-sdk-version 35 --target-sdk-version 35 "$T"/ores/*.flat
"$BT/zipalign" -f -p 4 "$T/overlay.apk" "$T/overlay-aligned.apk"
"$BT/apksigner" sign --ks "$KS" --ks-key-alias faceunlock --ks-pass pass:android --key-pass pass:android \
    --out "$OUT/FaceUnlockSettingsOverlay.apk" "$T/overlay-aligned.apk"

echo "==== verify"
"$BT/zipalign" -c -p 4 "$OUT/FaceUnlockSettingsOverlay.apk"
"$BT/apksigner" verify --print-certs "$OUT/FaceUnlockSettingsOverlay.apk" | head -5

(cd "$OUT" && sha256sum FaceUnlockSettingsOverlay.apk)
echo "OK: $OUT/FaceUnlockSettingsOverlay.apk"
