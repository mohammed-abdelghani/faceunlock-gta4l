#!/usr/bin/env bash
# Pack the M2 module zip (patched services.jar).
#
# Usage: pack_m2.sh <dir with services.jar> <output zip>
set -euo pipefail
IN=$(realpath "$1"); ZIP=$(realpath -m "$2")
ROOT=$(cd "$(dirname "$0")/.." && pwd)
M=$ROOT/module/m2

[[ -f $IN/services.jar ]] || { echo "need services.jar in $IN" >&2; exit 1; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp -r "$M"/. "$T"/
rm -f "$T"/system/framework/.keep
cp "$IN/services.jar" "$T/system/framework/"

if grep -rl $'\r' "$T" --include='*.sh' --include='*.prop' | grep .; then
    echo "CRLF found in module scripts" >&2; exit 1
fi
rm -f "$ZIP"
(cd "$T" && find . -exec touch -d '2026-01-01 00:00:00' {} + \
    && zip -q -X -r "$ZIP" module.prop customize.sh service.sh post-fs-data.sh system.prop system)
unzip -l "$ZIP"
sha256sum "$ZIP"
echo "OK: $ZIP"
