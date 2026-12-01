#!/system/bin/sh
MODDIR=${0%/*}
MODPATH=$MODDIR
CAMERA_DIR=/odm/etc/camera
LOGFILE="${MODDIR}/post-fs-data.log"

log() {
    echo "[$(date '+%H:%M:%S')] $*" >> "$LOGFILE"
}

: > "$LOGFILE"

# =============================================================================
# 1. Signal Fix: Systemless ColorOS oplusstanvbk.img (5G / CA / DSDA / RF NV)
#    Credit: rapperskull / muink / K58
# =============================================================================
MODFILE="${MODDIR}/nvbk/oplusstanvbk.img"
MODFILEMOUNTED="${MODDIR}/nvbk/mounted"
SLOT="$(resetprop ro.boot.slot_suffix 2>/dev/null || getprop ro.boot.slot_suffix)"
NVBK_PATH="/dev/block/bootdevice/by-name/oplusstanvbk${SLOT}"

log "Slot: ${SLOT}, target: ${NVBK_PATH}"

if [ -f "$MODFILE" ] && [ -L "$NVBK_PATH" ]; then
    ORIG="$(readlink -fn "$NVBK_PATH")"
    case "$ORIG" in
        *_mod)
            log "SKIP oplusstanvbk: ${NVBK_PATH} already points to ${ORIG} (another signal fix module may be active)"
            ;;
        *)
            rm -f "$MODFILEMOUNTED"
            cp "$MODFILE" "$MODFILEMOUNTED"
            DEV="${ORIG}_mod"

            if [ -e "$MODFILEMOUNTED" ]; then
                # Rename loop device to match /dev/block/sdX... prefix so gpt-utils
                # mark_boot_successful() can resolve the parent block device name.
                LOOP_DEV="$(/system/bin/losetup -sf "$MODFILEMOUNTED" 2>>"$LOGFILE")"
                if [ -z "$LOOP_DEV" ]; then
                    log "ERROR: Cannot create loop device for ${MODFILEMOUNTED}"
                elif ! mv -f "$LOOP_DEV" "$DEV" 2>>"$LOGFILE"; then
                    log "ERROR: Cannot rename loop device ${LOOP_DEV} -> ${DEV}"
                else
                    chcon "u:object_r:vendor_custom_ab_block_device:s0" "$DEV" 2>>"$LOGFILE"
                    ln -sf "$DEV" "$NVBK_PATH" 2>>"$LOGFILE"
                    log "OK oplusstanvbk: ${NVBK_PATH} -> ${DEV}"
                fi
            else
                log "ERROR: ${MODFILEMOUNTED} could not be created"
            fi
            ;;
    esac
else
    log "SKIP oplusstanvbk: source or symlink missing (MODFILE=${MODFILE}, NVBK_PATH=${NVBK_PATH})"
fi


# =============================================================================
# 2. Setting access permissions for ODM files
#    (set_perm_recursive is an installer-only function, undefined in boot scripts)
# =============================================================================
chown -R 0:0 "$MODPATH/odm"
find "$MODPATH/odm" -type d -exec chmod 0755 {} +
find "$MODPATH/odm" -type f -exec chmod 0644 {} +
[ -f "$MODPATH/odm/bin/hw/vendor.oplus.hardware.eid@1.0-service" ] && chmod 0755 "$MODPATH/odm/bin/hw/vendor.oplus.hardware.eid@1.0-service"


# =============================================================================
# 3. ODM Bind Mounts (Camera, Power Profile / 6260 mAh, Fastchg 24821)
# =============================================================================

# Mounting /odm/etc/camera/
mount --bind $MODDIR/odm/etc/camera/config /odm/etc/camera/config
mount --bind $MODDIR/odm/etc/camera/dng /odm/etc/camera/dng
# mount --bind $MODDIR/odm/etc/camera/facerestore /odm/etc/camera/facerestore
mount --bind $MODDIR/odm/etc/camera/omoji /odm/etc/camera/omoji
mount --bind $MODDIR/odm/etc/camera/Owl_Algo_model /odm/etc/camera/Owl_Algo_model
mount --bind $MODDIR/odm/etc/camera/CameraHWConfiguration.config /odm/etc/camera/CameraHWConfiguration.config
mount --bind $MODDIR/odm/etc/camera/camera_engmode.xml /odm/etc/camera/camera_engmode.xml
mount --bind $MODDIR/odm/etc/camera/eis_camera.vcfg /odm/etc/camera/eis_camera.vcfg
mount --bind $MODDIR/odm/etc/camera/fwk_config.json /odm/etc/camera/fwk_config.json
mount --bind $MODDIR/odm/etc/camera/mvg_sat_config.json /odm/etc/camera/mvg_sat_config.json
mount --bind $MODDIR/odm/etc/camera/oplus_eis_camera.vcfg /odm/etc/camera/oplus_eis_camera.vcfg
mount --bind $MODDIR/odm/etc/camera/settings_fdc_lite.txt /odm/etc/camera/settings_fdc_lite.txt
mount --bind $MODDIR/odm/etc/camera/settings_fdc.txt /odm/etc/camera/settings_fdc.txt
mount --bind $MODDIR/odm/etc/camera/vainr_cfg.json /odm/etc/camera/vainr_cfg.json


# Mounting /odm/etc/power_profile
mount --bind $MODDIR/odm/etc/power_profile /odm/etc/power_profile

# Mounting /odm/firmware/fastchg
mount --bind $MODDIR/odm/firmware/fastchg /odm/firmware/fastchg

# Mounting /odm/lib64/camera/
mount --bind $MODDIR/odm/lib64/camera /odm/lib64/camera

# Mounting /odm/lib64/hw/
mount --bind $MODDIR/odm/lib64/hw/camera.oemlayer.so /odm/lib64/hw/camera.oemlayer.so


# Changing SELinux context
chcon -R u:object_r:vendor_configs_file:s0 /odm/etc/camera
chcon -R u:object_r:vendor_file:s0 /odm/lib64/camera
chcon -R u:object_r:vendor_configs_file:s0 /odm/etc/power_profile
chcon -R u:object_r:vendor_configs_file:s0 /odm/firmware/fastchg
chcon u:object_r:vendor_file:s0 /odm/lib64/hw/camera.oemlayer.so

# Mask conflicting OxygenOS camera traversal config
TMPDIR=/data/adb/tmp/empty_dir
mkdir -p "$TMPDIR"
touch "$TMPDIR/oplus_camera_algo_traversal_config.json"
mount --bind "$TMPDIR/oplus_camera_algo_traversal_config.json" "$CAMERA_DIR/oplus_camera_algo_traversal_config.json"


# =============================================================================
# 4. 5G-A / NR-CA Native Feature Injection (non-destructive)
#    Enables native Oplus 5G-A (NR_ADVANCED) indicator and NR-CA RUS control
#    without overwriting stock features in my_product.
# =============================================================================
STOCK_FEATURE_XML="/my_product/etc/extension/com.oplus.oplus-feature.xml"
RUNTIME_DIR="${MODDIR}/runtime"
PATCHED_FEATURE_XML="${RUNTIME_DIR}/com.oplus.oplus-feature.xml"

if [ -f "$STOCK_FEATURE_XML" ] && grep -q '</oplus-config>' "$STOCK_FEATURE_XML"; then
    NEED_5GA=0
    NEED_NRCA=0
    grep -q 'oplus.software.radio.icon_nrad_5ga' "$STOCK_FEATURE_XML" || NEED_5GA=1
    grep -q 'oplus.software.radio.nr_nrca_rus_control' "$STOCK_FEATURE_XML" || NEED_NRCA=1

    if [ "$NEED_5GA" -eq 1 ] || [ "$NEED_NRCA" -eq 1 ]; then
        mkdir -p "$RUNTIME_DIR"
        ORIG_CTX=$(ls -Zd "$STOCK_FEATURE_XML" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)
        awk -v add_5ga="$NEED_5GA" -v add_nrca="$NEED_NRCA" '
            /<\/oplus-config>/ && !done {
                if (add_5ga == 1) print "    <oplus-feature name=\"oplus.software.radio.icon_nrad_5ga\"/>"
                if (add_nrca == 1) print "    <oplus-feature name=\"oplus.software.radio.nr_nrca_rus_control\"/>"
                done = 1
            }
            { print }
        ' "$STOCK_FEATURE_XML" > "$PATCHED_FEATURE_XML"

        if [ -s "$PATCHED_FEATURE_XML" ] && grep -q '</oplus-config>' "$PATCHED_FEATURE_XML"; then
            chown 0:0 "$PATCHED_FEATURE_XML"
            chmod 0644 "$PATCHED_FEATURE_XML"
            chcon "${ORIG_CTX:-u:object_r:system_file:s0}" "$PATCHED_FEATURE_XML" 2>>"$LOGFILE"
            if mount --bind "$PATCHED_FEATURE_XML" "$STOCK_FEATURE_XML" 2>>"$LOGFILE"; then
                log "OK 5G-A/NR-CA: bound patched ${STOCK_FEATURE_XML} (5ga=${NEED_5GA}, nrca=${NEED_NRCA}, ctx=${ORIG_CTX:-default})"
            else
                log "ERROR 5G-A/NR-CA: failed to bind ${STOCK_FEATURE_XML}"
            fi
        else
            log "ERROR 5G-A/NR-CA: generated feature XML failed validation, skipped"
            rm -f "$PATCHED_FEATURE_XML"
        fi
    else
        log "SKIP 5G-A/NR-CA: features already present in ${STOCK_FEATURE_XML}"
    fi
else
    log "SKIP 5G-A/NR-CA: ${STOCK_FEATURE_XML} not found or unexpected format"
fi
