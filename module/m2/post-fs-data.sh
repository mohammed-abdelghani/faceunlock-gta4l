#!/system/bin/sh
# Ensure the patched services.jar is mounted over /system/framework/services.jar.
# KernelSU Next mounts module files automatically; this script covers the case
# where the automatic mount did not run, and logs the result either way.
MODDIR=${0%/*}
LOG=$MODDIR/mount.log
SVC=$MODDIR/system/framework/services.jar
TARGET=/system/framework/services.jar

echo "== $(date) post-fs-data" >$LOG

[ -f "$SVC" ] || { echo "module services.jar missing: $SVC" >>$LOG; exit 0; }

chcon u:object_r:system_file:s0 "$SVC" 2>>$LOG
chmod 0644 "$SVC" 2>>$LOG

if cmp -s "$SVC" "$TARGET" 2>/dev/null; then
    echo "ok services.jar already in place" >>$LOG
else
    mount -o bind "$SVC" "$TARGET" >>$LOG 2>&1 \
        && echo "ok bind services.jar" >>$LOG \
        || echo "FAIL bind services.jar" >>$LOG
fi
sha256sum "$TARGET" >>$LOG 2>&1
