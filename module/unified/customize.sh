#!/system/bin/sh
# Unified OTA-safe Face Unlock installer.
MODDIR=${MODPATH:-${0%/*}}
. "$MODDIR/common.sh"

ui_print "- Installing Face Unlock (Unified OTA-Safe v2.0)"

# Disable legacy split modules if present so mounts never collide.
for old in faceunlock_app faceunlock_services; do
    if [ -d "/data/adb/modules/$old" ]; then
        touch "/data/adb/modules/$old/disable"
        ui_print "! Disabled legacy module: $old (safe to remove after reboot)"
    fi
done

mkdir -p "$STATE_DIR" "$CACHE_DIR"

# Permissions & SELinux contexts
set_perm_recursive "$MODDIR" 0 0 0755 0644
set_perm "$MODDIR/post-fs-data.sh" 0 0 0755
set_perm "$MODDIR/post-mount.sh" 0 0 0755
set_perm "$MODDIR/service.sh" 0 0 0755
set_perm "$MODDIR/common.sh" 0 0 0755

# Verify patcher can run against the current ROM's services.jar.
# If the legacy M2 module already mounted a patched services.jar, the patcher
# detects SenseHooks and returns exit code 10 (already patched); the real stock
# jar will be patched cleanly on the next cold boot in post-fs-data.sh.
if [ -f "$TARGET_SVC" ]; then
    cur_sha=$(sha256_of "$TARGET_SVC")
    out_jar="$CACHE_DIR/$cur_sha/services.jar"
    ui_print "- Checking/patching current ROM services.jar..."
    run_patcher "$TARGET_SVC" "$out_jar"
    rc=$?
    if [ "$rc" -eq 0 ]; then
        patched_sha=$(sha256_of "$out_jar")
        cat >"$STATE_ENV" <<EOF
PATCH_OK=1
STOCK_SHA=$cur_sha
PATCHED_SHA=$patched_sha
PATCHED_AT=$(date '+%Y-%m-%d %H:%M:%S')
EOF
        ui_print "- services.jar patched successfully (OTA-safe cache ready)"
    elif [ "$rc" -eq 10 ]; then
        ui_print "- Active services.jar is already patched; will re-patch stock jar on boot"
    else
        ui_print "! Patcher failed (rc=$rc) — stock services.jar will stay untouched"
        ui_print "! See $LOG_FILE for details"
    fi
else
    ui_print "! $TARGET_SVC not found; will attempt patch on next boot"
fi

# Configure non-root KernelSU profiles (prevents kernel_umount from hiding the
# Settings overlay or crashing com.android.faceunlock).
ensure_ksu_profile "com.android.settings" "1000"
ui_print "- Configured non-root no-umount profile for com.android.settings"
ui_print "- Reboot to activate Face Unlock."
