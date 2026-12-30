#!/usr/bin/env bash
# Build patcher.dex (on-device dexlib2 patcher for OTA-safe services.jar patching).
#
# Usage: build_patcher.sh <output patcher.dex>
#
# Required env vars:
#   JAVA_HOME  JDK 17 (default /usr/lib/jvm/java-17-openjdk-amd64)
#   R8         r8-8.5.35.jar (contains D8)
# Optional env vars:
#   PATCHER_LIB_DIR  directory containing pinned dexlib2 + guava jars
set -euo pipefail

OUT=$(realpath -m "$1")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/src/patcher/ServicesPatcher.java"
: "${JAVA_HOME:=/usr/lib/jvm/java-17-openjdk-amd64}" "${R8:?set R8 to r8.jar}"
LIB=${PATCHER_LIB_DIR:-$ROOT/tools/patcher-libs}

mkdir -p "$LIB" "$(dirname "$OUT")"

fetch() {
    local url=$1 dest=$2
    if [ ! -f "$dest" ]; then
        echo "downloading $url"
        curl -fsSL --retry 3 -o "$dest" "$url"
    fi
}

fetch "https://dl.google.com/android/maven2/com/android/tools/smali/smali-dexlib2/3.0.9/smali-dexlib2-3.0.9.jar" "$LIB/smali-dexlib2-3.0.9.jar"
fetch "https://dl.google.com/android/maven2/com/android/tools/smali/smali-util/3.0.9/smali-util-3.0.9.jar" "$LIB/smali-util-3.0.9.jar"
fetch "https://repo1.maven.org/maven2/com/google/guava/guava/31.1-android/guava-31.1-android.jar" "$LIB/guava-31.1-android.jar"
fetch "https://repo1.maven.org/maven2/com/google/guava/failureaccess/1.0.1/failureaccess-1.0.1.jar" "$LIB/failureaccess-1.0.1.jar"
fetch "https://repo1.maven.org/maven2/com/google/code/findbugs/jsr305/3.0.2/jsr305-3.0.2.jar" "$LIB/jsr305-3.0.2.jar"

CP="$LIB/smali-dexlib2-3.0.9.jar:$LIB/smali-util-3.0.9.jar:$LIB/guava-31.1-android.jar:$LIB/failureaccess-1.0.1.jar:$LIB/jsr305-3.0.2.jar"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/classes" "$T/dex"

echo "==== javac ServicesPatcher.java"
"$JAVA_HOME/bin/javac" -encoding UTF-8 --release 11 -cp "$CP" -d "$T/classes" "$SRC"
(cd "$T/classes" && "$JAVA_HOME/bin/jar" cf "$T/patcher.jar" .)

echo "==== d8 patcher.dex"
java -cp "$R8" com.android.tools.r8.D8 --release --min-api 30 \
    --output "$T/dex" \
    "$T/patcher.jar" \
    "$LIB/smali-dexlib2-3.0.9.jar" \
    "$LIB/smali-util-3.0.9.jar" \
    "$LIB/guava-31.1-android.jar" \
    "$LIB/failureaccess-1.0.1.jar" \
    "$LIB/jsr305-3.0.2.jar"

cp "$T/dex/classes.dex" "$OUT"
ls -lh "$OUT"
sha256sum "$OUT"
echo "OK: $OUT"
