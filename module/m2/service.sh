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
