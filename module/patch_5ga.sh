#!/system/bin/sh
# Non-destructively ensures Oplus native 5G-A & NR-CA feature flags exist in
# /my_product/etc/extension/com.oplus.oplus-feature.xml.
# Safe to call from both post-fs-data.sh (Magisk) and post-mount.sh
# (KernelSU / APatch, after parent overlays like scene_swap_controller mount).

MODDIR=${MODDIR:-${0%/*}}
LOGFILE="${MODDIR}/post-fs-data.log"
STAGE="${1:-unknown}"

if [ "$STAGE" = "webui" ] && [ -z "${OP13T_IN_GLOBAL_MNT:-}" ] && [ -r /proc/1/ns/mnt ] && nsenter --mount=/proc/1/ns/mnt -- true 2>/dev/null; then
    OP13T_IN_GLOBAL_MNT=1 exec nsenter --mount=/proc/1/ns/mnt -- /system/bin/sh "$0" "$@"
fi

log_5ga() {
    echo "[$(date '+%H:%M:%S')] [${STAGE}] $*" >> "$LOGFILE"
}

STOCK_FEATURE_XML="/my_product/etc/extension/com.oplus.oplus-feature.xml"
RUNTIME_DIR="${MODDIR}/runtime"
PATCHED_FEATURE_XML="${RUNTIME_DIR}/com.oplus.oplus-feature.xml"

if [ ! -f "$STOCK_FEATURE_XML" ] || ! grep -q '</oplus-config>' "$STOCK_FEATURE_XML"; then
    log_5ga "SKIP 5G-A/NR-CA: ${STOCK_FEATURE_XML} not found or unexpected format"
    exit 0
fi

NEED_5GA=0
NEED_NRCA=0
grep -q 'oplus.software.radio.icon_nrad_5ga' "$STOCK_FEATURE_XML" || NEED_5GA=1
grep -q 'oplus.software.radio.nr_nrca_rus_control' "$STOCK_FEATURE_XML" || NEED_NRCA=1

if [ "$NEED_5GA" -eq 0 ] && [ "$NEED_NRCA" -eq 0 ]; then
    log_5ga "OK 5G-A/NR-CA: features already active in ${STOCK_FEATURE_XML}"
    exit 0
fi

mkdir -p "$RUNTIME_DIR"
ORIG_CTX=$(ls -Zd "$STOCK_FEATURE_XML" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)
TMP_FEATURE_XML="${RUNTIME_DIR}/com.oplus.oplus-feature.xml.tmp"

awk -v add_5ga="$NEED_5GA" -v add_nrca="$NEED_NRCA" '
    /<\/oplus-config>/ && !done {
        if (add_5ga == 1) print "\t<oplus-feature name=\"oplus.software.radio.icon_nrad_5ga\"/>"
        if (add_nrca == 1) print "\t<oplus-feature name=\"oplus.software.radio.nr_nrca_rus_control\"/>"
        done = 1
    }
    { print }
' "$STOCK_FEATURE_XML" > "$TMP_FEATURE_XML"

if [ -s "$TMP_FEATURE_XML" ] && grep -q 'oplus.software.radio.icon_nrad_5ga' "$TMP_FEATURE_XML" && grep -q '</oplus-config>' "$TMP_FEATURE_XML"; then
    mv -f "$TMP_FEATURE_XML" "$PATCHED_FEATURE_XML"
    chown 0:0 "$PATCHED_FEATURE_XML"
    chmod 0644 "$PATCHED_FEATURE_XML"
    chcon "${ORIG_CTX:-u:object_r:system_file:s0}" "$PATCHED_FEATURE_XML" 2>>"$LOGFILE"
    if mount --bind "$PATCHED_FEATURE_XML" "$STOCK_FEATURE_XML" 2>>"$LOGFILE"; then
        log_5ga "OK 5G-A/NR-CA: bound patched ${STOCK_FEATURE_XML} (5ga=${NEED_5GA}, nrca=${NEED_NRCA}, ctx=${ORIG_CTX:-default})"
    else
        log_5ga "ERROR 5G-A/NR-CA: failed to bind ${STOCK_FEATURE_XML}"
    fi
else
    log_5ga "ERROR 5G-A/NR-CA: generated feature XML failed validation, skipped"
    rm -f "$TMP_FEATURE_XML"
fi
