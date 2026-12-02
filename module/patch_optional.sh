#!/system/bin/sh
# Applies user-configurable optional patches (eSIM, Thermal, UFCS, Wi-Fi)
# based on /data/adb/oneplus13t-fix/config.prop.
# Safe to call from both post-fs-data.sh (Magisk) and post-mount.sh (KSU/APatch).

MODDIR=${MODDIR:-${0%/*}}
LOGFILE="${MODDIR}/post-fs-data.log"
STAGE="${1:-unknown}"
RUNTIME_DIR="${MODDIR}/runtime"
OPT_DIR="${MODDIR}/optional"

log_opt() {
    echo "[$(date '+%H:%M:%S')] [${STAGE}] $*" >> "$LOGFILE"
}

# Load persistent configuration (initializes defaults if missing)
ESIM_MODE=2
ENABLE_THERMAL=1
ENABLE_UFCS=0
ENABLE_WIFI=0

if [ -f "${MODDIR}/config.sh" ]; then
    [ "$STAGE" = "post-fs-data" ] && sh "${MODDIR}/config.sh" init >/dev/null 2>&1
    while IFS='=' read -r k v; do
        case "$k" in
            ESIM_MODE) ESIM_MODE="$v" ;;
            ENABLE_THERMAL) ENABLE_THERMAL="$v" ;;
            ENABLE_UFCS) ENABLE_UFCS="$v" ;;
            ENABLE_WIFI) ENABLE_WIFI="$v" ;;
        esac
    done <<EOF
$(sh "${MODDIR}/config.sh" dump 2>/dev/null)
EOF
fi

bind_with_ctx() {
    _src="$1"
    _dst="$2"
    _default_ctx="${3:-u:object_r:vendor_configs_file:s0}"
    if [ ! -f "$_src" ] || [ ! -f "$_dst" ]; then
        return 1
    fi
    if cmp -s "$_src" "$_dst" 2>/dev/null; then
        return 2
    fi
    _ctx=$(ls -Zd "$_dst" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)
    chown 0:0 "$_src" 2>/dev/null
    chmod 0644 "$_src" 2>/dev/null
    chcon "${_ctx:-$_default_ctx}" "$_src" 2>>"$LOGFILE"
    mount --bind "$_src" "$_dst" 2>>"$LOGFILE"
}

# =============================================================================
# 1. eSIM Native Settings Entry (kinginu/oneplus13t-esim integration)
#    Default: ESIM_MODE=2 (independent eUICC LPA, works with eSTK.me/5ber/9eSIM)
# =============================================================================
case "$ESIM_MODE" in
    1|2)
        CUR_ESIM=$(getprop ro.vendor.oplus.esim.support 2>/dev/null)
        if [ "$CUR_ESIM" = "$ESIM_MODE" ]; then
            [ "$STAGE" = "post-fs-data" ] && log_opt "OK eSIM: ro.vendor.oplus.esim.support already ${ESIM_MODE}"
        else
            RESETPROP=""
            for rp in "$(command -v resetprop 2>/dev/null)" /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop; do
                if [ -n "$rp" ] && [ -x "$rp" ]; then
                    RESETPROP="$rp"
                    break
                fi
            done
            if [ -n "$RESETPROP" ]; then
                if "$RESETPROP" -n ro.vendor.oplus.esim.support "$ESIM_MODE" 2>>"$LOGFILE"; then
                    log_opt "OK eSIM: set ro.vendor.oplus.esim.support=${ESIM_MODE}"
                else
                    log_opt "ERROR eSIM: resetprop failed for ro.vendor.oplus.esim.support=${ESIM_MODE}"
                fi
            else
                log_opt "ERROR eSIM: resetprop binary not found"
            fi
        fi
        ;;
    *)
        [ "$STAGE" = "post-fs-data" ] && log_opt "SKIP eSIM: disabled by config (ESIM_MODE=${ESIM_MODE})"
        ;;
esac

# =============================================================================
# 2. ColorOS 24821 Thermal Profiles (Default: ENABLE_THERMAL=1)
#    Uses authentic ColorOS blobs under module/optional/thermal/ when synced.
# =============================================================================
if [ "$ENABLE_THERMAL" = "1" ]; then
    THERM_DIR="${OPT_DIR}/thermal"
    THERM_FOUND=0
    THERM_BOUND=0

    if [ -f "${THERM_DIR}/sys_high_temp_protect_OPPO_24821.xml" ] && [ -f "/odm/etc/temperature_profile/sys_high_temp_protect_OPPO_24875.xml" ]; then
        THERM_FOUND=$((THERM_FOUND + 1))
        bind_with_ctx "${THERM_DIR}/sys_high_temp_protect_OPPO_24821.xml" "/odm/etc/temperature_profile/sys_high_temp_protect_OPPO_24875.xml"
        _rc=$?
        [ "$_rc" -eq 0 ] || [ "$_rc" -eq 2 ] && THERM_BOUND=$((THERM_BOUND + 1))
    fi

    if [ -f "${THERM_DIR}/sys_thermal_control_config.xml" ] && [ -f "/odm/etc/temperature_profile/sys_thermal_control_config.xml" ]; then
        THERM_FOUND=$((THERM_FOUND + 1))
        bind_with_ctx "${THERM_DIR}/sys_thermal_control_config.xml" "/odm/etc/temperature_profile/sys_thermal_control_config.xml"
        _rc=$?
        [ "$_rc" -eq 0 ] || [ "$_rc" -eq 2 ] && THERM_BOUND=$((THERM_BOUND + 1))
    fi

    if [ -f "${THERM_DIR}/horae_target.conf" ] && [ -f "/odm/etc/horae/horae_target.conf" ]; then
        THERM_FOUND=$((THERM_FOUND + 1))
        bind_with_ctx "${THERM_DIR}/horae_target.conf" "/odm/etc/horae/horae_target.conf"
        _rc=$?
        [ "$_rc" -eq 0 ] || [ "$_rc" -eq 2 ] && THERM_BOUND=$((THERM_BOUND + 1))
    fi

    if [ "$THERM_FOUND" -eq 0 ]; then
        [ "$STAGE" = "post-fs-data" ] && log_opt "SKIP thermal: ColorOS 24821 thermal blobs not bundled yet (run Update Module to sync)"
    else
        log_opt "OK thermal: active ${THERM_BOUND}/${THERM_FOUND} ColorOS 24821 thermal profiles"
    fi
else
    [ "$STAGE" = "post-fs-data" ] && log_opt "SKIP thermal: disabled by config"
fi

# =============================================================================
# 3. UFCS Fast Charging Support (Default: ENABLE_UFCS=0)
#    Non-destructively flips ufcs_support -> true in devices_config.json.
# =============================================================================
if [ "$ENABLE_UFCS" = "1" ]; then
    DEV_CFG="/odm/etc/devices_config/devices_config.json"
    if [ ! -f "$DEV_CFG" ]; then
        log_opt "SKIP UFCS: ${DEV_CFG} not found"
    elif grep -q '"ufcs_support"[[:space:]]*:[[:space:]]*true' "$DEV_CFG" 2>/dev/null; then
        log_opt "OK UFCS: ufcs_support already true in ${DEV_CFG}"
    else
        mkdir -p "$RUNTIME_DIR"
        TMP_CFG="${RUNTIME_DIR}/devices_config.json.tmp"
        PATCHED_CFG="${RUNTIME_DIR}/devices_config.json"
        sed 's/"ufcs_support"[[:space:]]*:[[:space:]]*false/"ufcs_support": true/' "$DEV_CFG" > "$TMP_CFG"
        if [ -s "$TMP_CFG" ] && grep -q '"ufcs_support"[[:space:]]*:[[:space:]]*true' "$TMP_CFG" 2>/dev/null; then
            mv -f "$TMP_CFG" "$PATCHED_CFG"
            if bind_with_ctx "$PATCHED_CFG" "$DEV_CFG"; then
                log_opt "OK UFCS: bound patched ${DEV_CFG} (ufcs_support=true)"
            else
                log_opt "ERROR UFCS: failed to bind ${DEV_CFG}"
            fi
        else
            rm -f "$TMP_CFG"
            log_opt "ERROR UFCS: generated devices_config.json failed validation"
        fi
    fi
else
    [ "$STAGE" = "post-fs-data" ] && log_opt "SKIP UFCS: disabled by config (default off)"
fi

# =============================================================================
# 4. Wi-Fi Regional SAR Backoff / RF Tuning (Default: ENABLE_WIFI=0)
#    Prefers synced ColorOS optional/wifi blobs; falls back to zeroing India
#    wifisar.cfg TX power backoff indices while preserving regdb.bin (6GHz).
# =============================================================================
if [ "$ENABLE_WIFI" = "1" ]; then
    WIFI_OPT="${OPT_DIR}/wifi"
    WIFI_SAR="/odm/etc/wifi/wifisar.cfg"
    WIFI_BDF="/odm/etc/wifi/peach/bdwlan.elf"

    if [ -f "${WIFI_OPT}/wifisar.cfg" ] && [ -f "$WIFI_SAR" ]; then
        bind_with_ctx "${WIFI_OPT}/wifisar.cfg" "$WIFI_SAR"
        _rc=$?
        if [ "$_rc" -eq 0 ] || [ "$_rc" -eq 2 ]; then
            log_opt "OK Wi-Fi: ColorOS wifisar.cfg active"
        else
            log_opt "ERROR Wi-Fi: failed to bind ColorOS wifisar.cfg"
        fi
    elif [ -f "$WIFI_SAR" ]; then
        if ! grep -qE '^idx:[^;]+;\[([1-9]|[0-9]{2,}|0,[1-9])' "$WIFI_SAR" 2>/dev/null; then
            log_opt "OK Wi-Fi: wifisar.cfg SAR backoff already cleared"
        else
            mkdir -p "$RUNTIME_DIR"
            TMP_SAR="${RUNTIME_DIR}/wifisar.cfg.tmp"
            PATCHED_SAR="${RUNTIME_DIR}/wifisar.cfg"
            sed 's/^\(idx:[^;]*;\)\[[^]]*\]/\1[0,0]/' "$WIFI_SAR" > "$TMP_SAR"
            if [ -s "$TMP_SAR" ] && grep -q '^projectBit=' "$TMP_SAR" 2>/dev/null; then
                mv -f "$TMP_SAR" "$PATCHED_SAR"
                if bind_with_ctx "$PATCHED_SAR" "$WIFI_SAR"; then
                    log_opt "OK Wi-Fi: bound dynamic SAR-unlocked ${WIFI_SAR}"
                else
                    log_opt "ERROR Wi-Fi: failed to bind ${WIFI_SAR}"
                fi
            else
                rm -f "$TMP_SAR"
                log_opt "ERROR Wi-Fi: generated wifisar.cfg failed validation"
            fi
        fi
    else
        log_opt "SKIP Wi-Fi: ${WIFI_SAR} not found"
    fi

    if [ -f "${WIFI_OPT}/peach/bdwlan.elf" ] && [ -f "$WIFI_BDF" ]; then
        bind_with_ctx "${WIFI_OPT}/peach/bdwlan.elf" "$WIFI_BDF"
        _rc=$?
        if [ "$_rc" -eq 0 ] || [ "$_rc" -eq 2 ]; then
            log_opt "OK Wi-Fi: ColorOS bdwlan.elf active"
        else
            log_opt "ERROR Wi-Fi: failed to bind ColorOS bdwlan.elf"
        fi
    fi
else
    [ "$STAGE" = "post-fs-data" ] && log_opt "SKIP Wi-Fi: disabled by config (default off)"
fi
