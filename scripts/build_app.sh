#!/usr/bin/env bash
# Build FaceUnlock.apk (com.android.faceunlock, self-signed priv-app).
# Does not build the Settings overlay; see build_overlay.sh.
#
# Usage: build_app.sh <base system dir> <output dir>
#   <base system dir> must contain framework/framework.jar and
#   framework/framework-res.apk.
#
# Required tools (env vars):
#   JAVA_HOME        JDK 17
#   D2J              dex2jar 2.4.38 d2j-dex2jar.sh
#   R8               r8-8.5.35.jar (contains d8)
#   APKTOOL          apktool_2.12.1.jar (used by check_dex.py)
#   BT               Android build-tools 35 directory (aapt2, zipalign, apksigner)
#   KOTLIN_HOME      kotlin-compiler 2.0.21 directory
#   FACEUNLOCK_KEYSTORE  PKCS12 keystore, alias faceunlock, password android.
#                        If unset, a new key is generated under the output dir
#                        (CI always provides one from secrets).
#
# Notes:
#   - kotlin-stdlib, the AIDL stubs and vendorImplPrebuilt.jar are compiled
#     into the APK dex; the app process classpath has none of them.
#   - The four Megvii .so files are stored uncompressed and page-aligned in
#     the APK (extractNativeLibs=false) and loaded directly from the APK.
set -euo pipefail

SYS=$(realpath "$1")
OUT=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
APP=$ROOT/src/app
AIDL_SRC=$ROOT/src/services/java/vendor
UP=$ROOT/third_party/ParanoidSense
: "${JAVA_HOME:=/usr/lib/jvm/java-17-openjdk-amd64}" "${D2J:?}" "${R8:?}" "${APKTOOL:?}" "${BT:?}" "${KOTLIN_HOME:?}"
KS=${FACEUNLOCK_KEYSTORE:?set FACEUNLOCK_KEYSTORE to the PKCS12 keystore path}
[[ -f $UP/res/raw/model_file ]] || { echo "missing upstream files, run scripts/fetch_upstream.sh" >&2; exit 1; }
[[ -f $KS ]] || { echo "keystore not found: $KS" >&2; exit 1; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT" "$T"/{res,gen,kt,aidl,dex,lib/lib/arm64-v8a}

echo "==== classpath"
"$D2J" -f -o "$T/framework-cp.jar" "$SYS/framework/framework.jar" >/dev/null
CP=$T/framework-cp.jar

echo "==== aapt2 link"
for f in $(find "$APP/res" "$UP/res/raw" -type f); do "$BT/aapt2" compile "$f" -o "$T/res/"; done
"$BT/aapt2" link -o "$T/base.apk" --manifest "$APP/AndroidManifest.xml" -I "$SYS/framework/framework-res.apk" \
    --rename-manifest-package com.android.faceunlock --custom-package com.android.faceunlock \
    --java "$T/gen" --min-sdk-version 35 --target-sdk-version 35 "$T"/res/*.flat

echo "==== javac (AIDL stubs) + kotlinc"
"$JAVA_HOME/bin/javac" -nowarn -encoding UTF-8 --release 17 -proc:none -cp "$CP" -d "$T/aidl" $(find "$AIDL_SRC" -name '*.java')
"$KOTLIN_HOME/bin/kotlinc" -nowarn -jvm-target 17 -classpath "$CP:$UP/lib/vendorImplPrebuilt.jar:$T/aidl" -d "$T/kt" \
    $(find "$APP/src" -name '*.kt') $(find "$T/gen" -name '*.java')
"$JAVA_HOME/bin/javac" -nowarn -encoding UTF-8 --release 17 -proc:none -cp "$CP" -d "$T/kt" $(find "$T/gen" -name '*.java')
(cd "$T/kt" && "$JAVA_HOME/bin/jar" cf "$T/app.jar" .)
(cd "$T/aidl" && "$JAVA_HOME/bin/jar" cf "$T/aidl.jar" .)

echo "==== d8"
java -cp "$R8" com.android.tools.r8.D8 --release --min-api 35 --lib "$JAVA_HOME" --lib "$CP" --output "$T/dex" \
    "$T/app.jar" "$T/aidl.jar" "$UP/lib/vendorImplPrebuilt.jar" "$KOTLIN_HOME/lib/kotlin-stdlib.jar" 2>&1 \
    | grep -v -E "^Warning: (Expected stack map table|An error occurred when parsing kotlin metadata)" || true

echo "==== assemble APK"
cp "$T/base.apk" "$T/app.apk"
(cd "$T/dex" && zip -q "$T/app.apk" classes*.dex)
cp "$UP"/lib/lib*.so "$T/lib/lib/arm64-v8a/"
(cd "$T/lib" && zip -q -0 -r "$T/app.apk" lib)
"$BT/zipalign" -f -p 4 "$T/app.apk" "$T/app-aligned.apk"
"$BT/apksigner" sign --ks "$KS" --ks-key-alias faceunlock --ks-pass pass:android --key-pass pass:android \
    --out "$OUT/FaceUnlock.apk" "$T/app-aligned.apk"

echo "==== verify"
"$BT/zipalign" -c -p 4 "$OUT/FaceUnlock.apk"
"$BT/apksigner" verify --print-certs "$OUT/FaceUnlock.apk" | head -5
python3 -I - "$OUT/FaceUnlock.apk" <<'EOF'
import sys, zipfile
bad = [i.filename for i in zipfile.ZipFile(sys.argv[1]).infolist()
       if i.filename.endswith('.so') and i.compress_type != zipfile.ZIP_STORED]
sys.exit(f"compressed .so in APK: {bad}") if bad else print("native libs: stored, page-aligned")
EOF
APKTOOL="$APKTOOL" python3 -I "$ROOT/src/services/check_dex.py" --boot "$CP" "$OUT/FaceUnlock.apk"
python3 -I "$ROOT/scripts/check_permissions.py" "$APP/AndroidManifest.xml" "$ROOT/src/app-files"

(cd "$OUT" && sha256sum FaceUnlock.apk)
echo "OK: $OUT/FaceUnlock.apk"
