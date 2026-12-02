#!/system/bin/sh
# Persistent feature configuration helper for oneplus13t-fix.
# Config lives under /data/adb/oneplus13t-fix/config.prop so user toggles survive module upgrades.
#
# Usage:
#   sh config.sh init
#   sh config.sh dump
#   sh config.sh get <KEY>
#   sh config.sh set <KEY> <VALUE>

CONFIG_DIR="${OP13T_CONFIG_DIR:-/data/adb/oneplus13t-fix}"
CONFIG_FILE="${CONFIG_DIR}/config.prop"

# Default feature flags
DEFAULT_ESIM_MODE=2
DEFAULT_ENABLE_THERMAL=1
DEFAULT_ENABLE_UFCS=0
DEFAULT_ENABLE_WIFI=0

read_raw() {
    if [ -r "$CONFIG_FILE" ]; then
        grep "^${1}=" "$CONFIG_FILE" 2>/dev/null | tail -n 1 | cut -d'=' -f2- | tr -d '\r\n '
    fi
}

validate_pair() {
    case "$1" in
        ESIM_MODE)
            case "$2" in
                0|1|2) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        ENABLE_THERMAL|ENABLE_UFCS|ENABLE_WIFI)
            case "$2" in
                0|1) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        *)
            return 1
            ;;
    esac
}

load_effective() {
    ESIM_MODE=$(read_raw ESIM_MODE)
    validate_pair ESIM_MODE "$ESIM_MODE" || ESIM_MODE="$DEFAULT_ESIM_MODE"

    ENABLE_THERMAL=$(read_raw ENABLE_THERMAL)
    validate_pair ENABLE_THERMAL "$ENABLE_THERMAL" || ENABLE_THERMAL="$DEFAULT_ENABLE_THERMAL"

    ENABLE_UFCS=$(read_raw ENABLE_UFCS)
    validate_pair ENABLE_UFCS "$ENABLE_UFCS" || ENABLE_UFCS="$DEFAULT_ENABLE_UFCS"

    ENABLE_WIFI=$(read_raw ENABLE_WIFI)
    validate_pair ENABLE_WIFI "$ENABLE_WIFI" || ENABLE_WIFI="$DEFAULT_ENABLE_WIFI"
}

write_config() {
    mkdir -p "$CONFIG_DIR" || return 1
    TMP_FILE="${CONFIG_FILE}.tmp.$$"
    cat > "$TMP_FILE" <<EOF
# OnePlus 13T Fix - Persistent Feature Configuration
# Changes take effect after reboot.
# ESIM_MODE: 0=off, 1=SIM2 GPIO switch (ColorOS), 2=independent eUICC LPA (recommended for eSTK/5ber)
ESIM_MODE=${ESIM_MODE}
# ENABLE_THERMAL: 1=apply ColorOS 24821 thermal profiles when bundled, 0=stock
ENABLE_THERMAL=${ENABLE_THERMAL}
# ENABLE_UFCS: 1=enable ufcs_support in devices_config.json, 0=stock (default off)
ENABLE_UFCS=${ENABLE_UFCS}
# ENABLE_WIFI: 1=apply Wi-Fi SAR/BDF tuning, 0=stock (default off)
ENABLE_WIFI=${ENABLE_WIFI}
EOF
    chmod 0644 "$TMP_FILE" 2>/dev/null
    mv -f "$TMP_FILE" "$CONFIG_FILE"
}

CMD="${1:-dump}"
case "$CMD" in
    init)
        load_effective
        write_config
        ;;
    dump)
        load_effective
        echo "ESIM_MODE=${ESIM_MODE}"
        echo "ENABLE_THERMAL=${ENABLE_THERMAL}"
        echo "ENABLE_UFCS=${ENABLE_UFCS}"
        echo "ENABLE_WIFI=${ENABLE_WIFI}"
        ;;
    get)
        KEY="$2"
        load_effective
        case "$KEY" in
            ESIM_MODE) echo "$ESIM_MODE" ;;
            ENABLE_THERMAL) echo "$ENABLE_THERMAL" ;;
            ENABLE_UFCS) echo "$ENABLE_UFCS" ;;
            ENABLE_WIFI) echo "$ENABLE_WIFI" ;;
            *) echo "Invalid key: $KEY" >&2; exit 1 ;;
        esac
        ;;
    set)
        KEY="$2"
        VAL="$3"
        if ! validate_pair "$KEY" "$VAL"; then
            echo "Invalid config pair: ${KEY}=${VAL}" >&2
            exit 1
        fi
        load_effective
        case "$KEY" in
            ESIM_MODE) ESIM_MODE="$VAL" ;;
            ENABLE_THERMAL) ENABLE_THERMAL="$VAL" ;;
            ENABLE_UFCS) ENABLE_UFCS="$VAL" ;;
            ENABLE_WIFI) ENABLE_WIFI="$VAL" ;;
        esac
        write_config || exit 1
        echo "OK ${KEY}=${VAL}"
        ;;
    *)
        echo "Usage: $0 {init|dump|get <KEY>|set <KEY> <VAL>}" >&2
        exit 1
        ;;
esac
