#!/system/bin/sh
# Bootloop protection: if system_server has already restarted 3 times before
# boot completes, disable this module, save the crash log and reboot.
MODDIR=${0%/*}
LOG=$MODDIR/service.log

until [ "$(getprop sys.boot_completed)" = 1 ]; do
    n=$(getprop sys.system_server.start_count)
    if [ -n "$n" ] && [ "$n" -ge 3 ]; then
        echo "$(date) system_server started $n times before boot_completed: disabling module" >>$LOG
        logcat -b crash -d > $MODDIR/crash-$(date +%Y%m%d-%H%M%S).log 2>&1
        touch $MODDIR/disable
        sync
        reboot
        exit 0
    fi
    sleep 2
done

echo "$(date) boot_completed, system_server start_count=$(getprop sys.system_server.start_count)" >>$LOG

# Grant CAMERA to the app. default-permissions may not cover runtime grants
# on this build, so do it explicitly once pm is available.
i=0
while [ $i -lt 60 ]; do
    pm path com.android.faceunlock >/dev/null 2>&1 && break
    sleep 1; i=$((i + 1))
done
echo "$(date) pm ready after ${i}s, pm path -> $(pm path com.android.faceunlock 2>&1)" >>$LOG

for i in 1 2 3 4 5; do
    out=$(pm grant com.android.faceunlock android.permission.CAMERA 2>&1)
    if [ -z "$out" ] || echo "$out" | grep -q "already granted"; then
        echo "ok grant CAMERA (attempt $i): ${out:-granted}" >>$LOG
        break
    fi
    echo "retry grant CAMERA (attempt $i): $out" >>$LOG
    sleep 3
done
