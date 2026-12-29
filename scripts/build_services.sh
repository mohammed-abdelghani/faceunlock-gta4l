#!/usr/bin/env bash
# Build a patched services.jar for the gta4l base image.
#
# Usage: build_services.sh <base system dir> <output dir>
#   <base system dir> must contain:
#     framework/framework.jar
#     framework/services.jar
#     apex/com.android.art.capex      (or .apex / com.google.android.art.*)
#
# Required tools (env vars):
#   JAVA_HOME   JDK 17
#   D2J         dex2jar 2.4.38 d2j-dex2jar.sh
#   R8          r8-8.5.35.jar (contains d8)
#   APKTOOL     apktool_2.12.1.jar
#   BT          Android build-tools 35 directory (zipalign)
#
# Steps:
#   1. src/services/build_dex.sh compiles the Sense framework classes into classes4.dex
#   2. apktool decompiles services.jar, apply_hooks.py patches the smali tree
#   3. apktool rebuilds; only the rebuilt classes.dex is swapped in, all other
#      entries of the original jar are preserved byte-for-byte
#   4. classes4.dex is appended, result is zipaligned
#   5. verification: SenseHooks markers must be present in the rebuilt smali,
#      and check_dex.py must pass on the new dex
set -euo pipefail

SYS=$(realpath "$1")
OUT=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
: "${JAVA_HOME:=/usr/lib/jvm/java-17-openjdk-amd64}" "${D2J:?}" "${R8:?}" "${APKTOOL:?}" "${BT:?}"

for f in framework/framework.jar framework/services.jar; do
    [[ -f $SYS/$f ]] || { echo "missing $SYS/$f" >&2; exit 1; }
done
[[ -e $SYS/apex/com.android.art.capex || -e $SYS/apex/com.google.android.art.capex \
   || -e $SYS/apex/com.android.art.apex || -e $SYS/apex/com.google.android.art.apex ]] \
    || { echo "missing ART apex under $SYS/apex" >&2; exit 1; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT" "$T/svc"

echo "==== step 1: compile Sense framework classes (classes4.dex)"
bash "$ROOT/src/services/build_dex.sh" "$SYS" "$T/classes4.dex"
[[ -s $T/classes4.dex ]] || { echo "classes4.dex was not produced" >&2; exit 1; }

echo "==== step 2: decompile services.jar and apply smali hooks"
java -jar "$APKTOOL" d -f -r -o "$T/svc" "$SYS/framework/services.jar" >/dev/null
sleep 1; touch "$T/.patch_stamp"; sleep 1
python3 -I "$ROOT/src/services/apply_hooks.py" "$T/svc" | tee "$T/hooks.log"
grep -q "FAIL" "$T/hooks.log" && { echo "apply_hooks.py reported FAIL" >&2; exit 1; }

for marker in "SenseHooks;->canUseProvider" "SenseHooks;->getProviders" \
              "SenseHooks;->enforceInternal" "SenseHooks;->hasInternal"; do
    grep -rqF -- "$marker" "$T/svc"/smali* \
        || { echo "patch marker $marker missing from smali" >&2; exit 1; }
done

echo "==== step 3: rebuild smali and assemble services.jar"
java -jar "$APKTOOL" b -f "$T/svc" -o "$T/svc_rebuilt.jar" >/dev/null

python3 -I - "$SYS/framework/services.jar" "$T/svc_rebuilt.jar" "$T/classes4.dex" "$T/services.jar" <<'EOF'
import sys, zipfile
orig, rebuilt, sense_dex, out = sys.argv[1:]
src = zipfile.ZipFile(orig)
new_cls = zipfile.ZipFile(rebuilt).read('classes.dex')
sense = open(sense_dex, 'rb').read()
with zipfile.ZipFile(out, 'w') as z:
    for info in src.infolist():
        data = new_cls if info.filename == 'classes.dex' else src.read(info)
        zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
        zi.compress_type = info.compress_type
        zi.external_attr = info.external_attr
        z.writestr(zi, data)
        if info.filename == 'classes3.dex':
            z4 = zipfile.ZipInfo('classes4.dex', date_time=info.date_time)
            z4.compress_type = info.compress_type
            z4.external_attr = info.external_attr
            z.writestr(z4, sense)
EOF

"$BT/zipalign" -f -p 4 "$T/services.jar" "$OUT/services.jar"
cp "$T/classes4.dex" "$OUT/sense-classes4.dex"

echo "==== step 4: verification"
APKTOOL="$APKTOOL" python3 -I "$ROOT/src/services/check_dex.py" "$OUT/services.jar"

(cd "$OUT" && sha256sum services.jar sense-classes4.dex)
echo "OK: $OUT/services.jar"
