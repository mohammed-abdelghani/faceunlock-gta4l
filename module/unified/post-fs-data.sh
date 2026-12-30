#!/system/bin/sh
# Runs before module overlays are mounted, so /system/framework/services.jar is
# always the clean stock ROM jar (including immediately after an OTA update).
MODDIR=${0%/*}
. "$MODDIR/common.sh"

mkdir -p "$STATE_DIR" "$CACHE_DIR"
log_msg "=== post-fs-data (build=$(getprop ro.build.display.id)) ==="

[ -f "$TARGET_SVC" ] || { log_msg "ERROR: $TARGET_SVC missing"; exit 0; }

CUR_SHA=$(sha256_of "$TARGET_SVC")
PATCH_OK=0
STOCK_SHA=""
PATCHED_SHA=""
[ -f "$STATE_ENV" ] && . "$STATE_ENV"

# Fast path: current ROM jar is already our cached patched jar (e.g. soft-reboot).
if [ "$PATCH_OK" = "1" ] && [ -n "$PATCHED_SHA" ] && [ "$CUR_SHA" = "$PATCHED_SHA" ]; then
    log_msg "Active services.jar already matches PATCHED_SHA=$PATCHED_SHA"
    exit 0
fi

# Fast path: same stock ROM as last successful patch and cached jar is intact.
CACHED="$CACHE_DIR/$CUR_SHA/services.jar"
if [ "$PATCH_OK" = "1" ] && [ "$CUR_SHA" = "$STOCK_SHA" ] && [ -f "$CACHED" ] \
    && [ "$(sha256_of "$CACHED")" = "$PATCHED_SHA" ]; then
    log_msg "Cache hit for stock services.jar $CUR_SHA"
    exit 0
fi

# First boot after install OR after a ROM/OTA update: re-patch stock jar!
log_msg "Stock services.jar changed ($STOCK_SHA -> $CUR_SHA): running on-device patcher"
rm -rf "$CACHE_DIR"/*

run_patcher "$TARGET_SVC" "$CACHED"
rc=$?
if [ "$rc" -eq 0 ]; then
    NEW_PATCHED_SHA=$(sha256_of "$CACHED")
    cat >"$STATE_ENV" <<EOF
PATCH_OK=1
STOCK_SHA=$CUR_SHA
PATCHED_SHA=$NEW_PATCHED_SHA
PATCHED_AT=$(date '+%Y-%m-%d %H:%M:%S')
EOF
    log_msg "OK patched services.jar: stock=$CUR_SHA patched=$NEW_PATCHED_SHA"
elif [ "$rc" -eq 10 ]; then
    log_msg "Target jar already contains SenseHooks; skipping"
else
    cat >"$STATE_ENV" <<EOF
PATCH_OK=0
STOCK_SHA=$CUR_SHA
PATCHED_SHA=
LAST_ERR=rc_$rc
PATCHED_AT=$(date '+%Y-%m-%d %H:%M:%S')
EOF
    log_msg "FAIL patching services.jar (rc=$rc); leaving stock jar unmounted for safety"
fi
