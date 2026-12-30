#!/system/bin/sh
# Bootloop guard, runtime permission grant, KernelSU profile enforcement, and
# module.prop live status reporting.
MODDIR=${0%/*}
. "$MODDIR/common.sh"

until [ "$(getprop sys.boot_completed)" = 1 ]; do
    n=$(getprop sys.system_server.start_count)
    if [ -n "$n" ] && [ "$n" -ge 3 ]; then
        log_msg "BOOTLOOP GUARD: system_server started $n times before boot_completed; disabling module"
        logcat -b crash -d > "$STATE_DIR/crash-$(date +%Y%m%d-%H%M%S).log" 2>&1
        touch "$MODDIR/disable"
        sync
        reboot
        exit 0
    fi
    sleep 2
done

log_msg "boot_completed (start_count=$(getprop sys.system_server.start_count))"

# Wait for package manager and grant CAMERA to com.android.faceunlock.
i=0
while [ $i -lt 60 ]; do
    pm path com.android.faceunlock >/dev/null 2>&1 && break
    sleep 1; i=$((i + 1))
done

for attempt in 1 2 3 4 5; do
    out=$(pm grant com.android.faceunlock android.permission.CAMERA 2>&1)
    if [ -z "$out" ] || echo "$out" | grep -q "already granted"; then
        log_msg "ok grant CAMERA (attempt $attempt)"
        break
    fi
    sleep 3
done

# Ensure non-root umount_modules=false profiles exist (survives KSU resets).
ensure_all_profiles

# Update module.prop description with live status.
PATCH_OK=0
STOCK_SHA=""
LAST_ERR=""
[ -f "$STATE_ENV" ] && . "$STATE_ENV"
short_sha=$(echo "$STOCK_SHA" | cut -c1-8)
if [ "$PATCH_OK" = "1" ] && [ -n "$short_sha" ]; then
    set_module_desc "[Active — services.jar patched for ${short_sha}] Unified ParanoidSense face unlock (OTA-safe)."
elif [ -n "$LAST_ERR" ]; then
    set_module_desc "[Patch skipped: ${LAST_ERR} — stock services.jar kept safely] Check state/patch.log."
else
    set_module_desc "[Pending patch on next boot] Unified ParanoidSense face unlock (OTA-safe)."
fi
