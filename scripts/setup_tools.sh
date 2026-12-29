#!/usr/bin/env bash
# Download and verify the pinned build tools used by the workflows.
# Usage: setup_tools.sh <tools dir>
# Writes D2J, R8, APKTOOL, BT, KOTLIN_HOME to $GITHUB_ENV when running in Actions.
set -euo pipefail

DEST=$(realpath -m "${1:-tools}")
mkdir -p "$DEST"

fetch() { # url dest
    local url=$1 out=$2
    if [ ! -f "$out" ]; then
        echo "downloading $url"
        curl -fsSL --retry 3 -o "$out" "$url"
    fi
}

# dex2jar 2.4.38 (d2j-dex2jar.sh)
if ! find "$DEST" -name d2j-dex2jar.sh | grep -q .; then
    fetch "https://github.com/ThexXTURBOXx/dex2jar/releases/download/2.4.38/dex-tools-2.4.38.zip" "$DEST/dex-tools.zip"
    echo "5d88e269bd120852fec68de268f6900f5466601e06ca8c16611f4377c6254e5c  $DEST/dex-tools.zip" | sha256sum -c -
    unzip -q -o "$DEST/dex-tools.zip" -d "$DEST/dex-tools-tmp"
    mv "$DEST/dex-tools-tmp"/* "$DEST/" 2>/dev/null || cp -r "$DEST/dex-tools-tmp"/* "$DEST/"
    rm -rf "$DEST/dex-tools-tmp"
fi
D2J=$(find "$DEST" -name d2j-dex2jar.sh | head -1)
chmod +x "$D2J"

# r8 8.5.35 (contains d8)
fetch "https://dl.google.com/android/maven2/com/android/tools/r8/8.5.35/r8-8.5.35.jar" "$DEST/r8.jar"
R8=$DEST/r8.jar

# apktool 2.12.1
if [ ! -f "$DEST/apktool.jar" ]; then
    fetch "https://github.com/iBotPeaches/Apktool/releases/download/v2.12.1/apktool_2.12.1.jar" "$DEST/apktool.jar"
    echo "66cf4524a4a45a7f56567d08b2c9b6ec237bcdd78cee69fd4a59c8a0243aeafa  $DEST/apktool.jar" | sha256sum -c -
fi
APKTOOL=$DEST/apktool.jar

# Android build-tools 35
if [ ! -x "$DEST/build-tools/aapt2" ]; then
    fetch "https://dl.google.com/android/repository/build-tools_r35_linux.zip" "$DEST/build-tools.zip"
    unzip -q -o "$DEST/build-tools.zip" -d "$DEST/bt-tmp"
    BT_DIR=$(find "$DEST/bt-tmp" -mindepth 1 -maxdepth 1 -type d | head -1)
    [ -n "$BT_DIR" ] && [ -x "$BT_DIR/aapt2" ] || { echo "unexpected build-tools archive layout" >&2; exit 1; }
    mv "$BT_DIR" "$DEST/build-tools"
    rm -rf "$DEST/bt-tmp" "$DEST/build-tools.zip"
fi
BT=$DEST/build-tools

# kotlin-compiler 2.0.21
if [ ! -x "$DEST/kotlinc/bin/kotlinc" ]; then
    fetch "https://github.com/JetBrains/kotlin/releases/download/v2.0.21/kotlin-compiler-2.0.21.zip" "$DEST/kotlin.zip"
    unzip -q -o "$DEST/kotlin.zip" -d "$DEST/kotlin-tmp"
    if [ -d "$DEST/kotlin-tmp/kotlinc" ]; then
        mv "$DEST/kotlin-tmp/kotlinc" "$DEST/kotlinc"
    else
        mv "$DEST/kotlin-tmp" "$DEST/kotlinc"
    fi
    rm -rf "$DEST/kotlin-tmp" "$DEST/kotlin.zip"
fi
KOTLIN_HOME=$DEST/kotlinc

echo "tools ready:"
echo "  D2J=$D2J"
echo "  R8=$R8"
echo "  APKTOOL=$APKTOOL"
echo "  BT=$BT"
echo "  KOTLIN_HOME=$KOTLIN_HOME"

if [ -n "${GITHUB_ENV:-}" ]; then
    {
        echo "D2J=$D2J"
        echo "R8=$R8"
        echo "APKTOOL=$APKTOOL"
        echo "BT=$BT"
        echo "KOTLIN_HOME=$KOTLIN_HOME"
    } >> "$GITHUB_ENV"
fi
