#!/system/bin/sh
# Runs after metamodule overlays (e.g. meta-overlayfs) are mounted and before
# zygote starts. Bind-mounting here guarantees the patched services.jar sits on
# top of any /system overlay (and avoids dual-mount issues).
MODDIR=${0%/*}
. "$MODDIR/common.sh"

[ -f "$STATE_ENV" ] || { log_msg "post-mount: no patch.env"; exit 0; }
PATCH_OK=0
STOCK_SHA=""
PATCHED_SHA=""
. "$STATE_ENV"

if [ "$PATCH_OK" != "1" ] || [ -z "$STOCK_SHA" ] || [ -z "$PATCHED_SHA" ]; then
    log_msg "post-mount: patch inactive (PATCH_OK=$PATCH_OK); keeping stock services.jar"
    exit 0
fi

CACHED="$CACHE_DIR/$STOCK_SHA/services.jar"
if [ ! -f "$CACHED" ]; then
    log_msg "post-mount: missing cached jar $CACHED; keeping stock services.jar"
    exit 0
fi

cur_sha=$(sha256_of "$TARGET_SVC")
if [ "$cur_sha" = "$PATCHED_SHA" ]; then
    log_msg "post-mount: services.jar already patched ($PATCHED_SHA)"
    exit 0
fi

chcon u:object_r:system_file:s0 "$CACHED" 2>/dev/null || true
chmod 0644 "$CACHED" 2>/dev/null || true
if mount -o bind "$CACHED" "$TARGET_SVC" >>"$LOG_FILE" 2>&1; then
    log_msg "post-mount: OK bind-mounted patched services.jar ($PATCHED_SHA)"
else
    log_msg "post-mount: FAIL bind-mount patched services.jar"
fi
