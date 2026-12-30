#!/system/bin/sh
# Shared helpers for the unified OTA-safe Face Unlock module.

TARGET_SVC=/system/framework/services.jar
STATE_DIR="$MODDIR/state"
STATE_ENV="$STATE_DIR/patch.env"
CACHE_DIR="$MODDIR/cache"
PATCHER_DEX="$MODDIR/patch/patcher.dex"
SENSE_DEX="$MODDIR/patch/sense-classes.dex"
LOG_FILE="$STATE_DIR/patch.log"

log_msg() {
    mkdir -p "$STATE_DIR"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >>"$LOG_FILE"
}

find_dalvikvm() {
    for bin in /apex/com.android.art/bin/dalvikvm64 /apex/com.android.art/bin/dalvikvm /system/bin/dalvikvm64 /system/bin/dalvikvm; do
        if [ -x "$bin" ]; then
            echo "$bin"
            return 0
        fi
    done
    return 1
}

set_module_desc() {
    new_desc="$1"
    prop="$MODDIR/module.prop"
    [ -f "$prop" ] || return 0
    tmp="$prop.tmp"
    awk -v d="$new_desc" 'BEGIN{done=0} /^description=/{print "description=" d; done=1; next} {print} END{if(!done) print "description=" d}' "$prop" >"$tmp" 2>/dev/null \
        && mv -f "$tmp" "$prop" \
        || rm -f "$tmp"
}

sha256_of() {
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
}

run_patcher() {
    # Args: <input services.jar> <output services.jar>
    in_jar="$1"
    out_jar="$2"
    dvm=$(find_dalvikvm) || {
        log_msg "ERROR: dalvikvm not found"
        return 1
    }
    [ -f "$PATCHER_DEX" ] || { log_msg "ERROR: missing $PATCHER_DEX"; return 1; }
    [ -f "$SENSE_DEX" ] || { log_msg "ERROR: missing $SENSE_DEX"; return 1; }

    mkdir -p "$(dirname "$out_jar")" "$STATE_DIR/dalvik/dalvik-cache"
    rm -f "$out_jar.tmp"

    log_msg "Running patcher: $dvm on $in_jar"
    ANDROID_DATA="$STATE_DIR/dalvik" \
    ANDROID_ROOT=/system \
    TMPDIR="$STATE_DIR" \
    "$dvm" -Xmx512m -Xnoimage-dex2oat \
        -cp "$PATCHER_DEX" \
        com.facework.patcher.ServicesPatcher \
        "$in_jar" "$SENSE_DEX" "$out_jar.tmp" >>"$LOG_FILE" 2>&1
    rc=$?

    if [ "$rc" -eq 0 ] && [ -s "$out_jar.tmp" ]; then
        mv -f "$out_jar.tmp" "$out_jar"
        chcon u:object_r:system_file:s0 "$out_jar" 2>/dev/null || true
        chmod 0644 "$out_jar" 2>/dev/null || true
        return 0
    fi

    rm -f "$out_jar.tmp"
    return "$rc"
}

ensure_ksu_profile() {
    # Args: <package> <uid>
    pkg="$1"
    uid="$2"
    ksud=/data/adb/ksud
    [ -x "$ksud" ] || return 0
    [ -n "$uid" ] || return 0

    cur=$("$ksud" profile get "$pkg" 2>/dev/null || true)
    # Already non-root with umount_modules=false? Skip unnecessary write.
    if echo "$cur" | grep -q '"allow_su": false' \
        && echo "$cur" | grep -q '"umount_modules": false'; then
        return 0
    fi

    printf '{"key":"%s","uid":%s,"allow_su":false,"non_root":{"use_default":false,"umount_modules":false}}\n' "$pkg" "$uid" \
        | "$ksud" profile set >>"$LOG_FILE" 2>&1 \
        && log_msg "Applied non-root umount_modules=false profile for $pkg (uid=$uid)" \
        || log_msg "WARN: failed to apply profile for $pkg (uid=$uid)"
}

ensure_all_profiles() {
    ensure_ksu_profile "com.android.settings" "1000"
    fu_uid=$(cmd package list packages -U com.android.faceunlock 2>/dev/null | sed -n 's/.*uid:\([0-9]*\).*/\1/p' | head -n 1)
    [ -n "$fu_uid" ] && ensure_ksu_profile "com.android.faceunlock" "$fu_uid"
}
