#!/system/bin/sh
# Collects live patch status for OnePlus 13T Fix WebUI & CLI diagnostics.
# Outputs a deterministic section + tab-delimited format safe for Android /system/bin/sh.

PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/vendor/bin:${PATH}"
export PATH

if [ -z "${OP13T_IN_GLOBAL_MNT:-}" ] && [ -r /proc/1/ns/mnt ] && nsenter --mount=/proc/1/ns/mnt -- true 2>/dev/null; then
    OP13T_IN_GLOBAL_MNT=1 exec nsenter --mount=/proc/1/ns/mnt -- /system/bin/sh "$0" "$@"
fi

MODDIR=${MODDIR:-${0%/*}}
MOUNTINFO="/proc/1/mountinfo"
[ -r "$MOUNTINFO" ] || MOUNTINFO="/proc/self/mountinfo"

clean() {
    printf '%s' "$1" | tr '\t\r\n' '   '
}

emit_kv() {
    printf '%s=%s\n' "$1" "$(clean "$2")"
}

emit_item() {
    # id, group, status(ok|warn|fail|info), title, summary, detail(;; separated), tip
    printf 'ITEM\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$(clean "$1")" \
        "$(clean "$2")" \
        "$(clean "$3")" \
        "$(clean "$4")" \
        "$(clean "$5")" \
        "$(clean "$6")" \
        "$(clean "$7")"
}

is_mounted() {
    awk -v p="$1" '$5 == p { found=1; exit } END { exit !found }' "$MOUNTINFO" 2>/dev/null
}

is_odm_patched() {
    if is_mounted "$1"; then
        return 0
    fi
    if [ -e "$1" ] && awk -v p="$2" '$5 == p && /oneplus13t-fix/ { found=1; exit } END { exit !found }' "$MOUNTINFO" 2>/dev/null; then
        return 0
    fi
    return 1
}

read_prop_file() {
    grep "^${1}=" "${MODDIR}/module.prop" 2>/dev/null | head -n 1 | cut -d'=' -f2-
}

ver_num() {
    echo "$1" | awk -F. '{ printf("%d%03d%03d%03d\n", $1+0, $2+0, $3+0, $4+0); }'
}

# =============================================================================
# 1. Device & Module Metadata
# =============================================================================
MOD_ID=$(read_prop_file id)
MOD_NAME=$(read_prop_file name)
MOD_VER=$(read_prop_file version)
MOD_CODE=$(read_prop_file versionCode)
MOD_AUTHOR=$(read_prop_file author)

MODEL=$(getprop ro.product.model 2>/dev/null)
MARKET_NAME=$(getprop ro.vendor.oplus.market.name 2>/dev/null)
PRJNAME=$(getprop ro.boot.prjname 2>/dev/null)
DISPLAY_ID=$(getprop ro.build.display.id 2>/dev/null)
OPLUS_VER=$(getprop ro.build.version.oplusrom 2>/dev/null)
ANDROID_VER=$(getprop ro.build.version.release 2>/dev/null)
SLOT=$(resetprop ro.boot.slot_suffix 2>/dev/null || getprop ro.boot.slot_suffix 2>/dev/null)
KERNEL_FULL=$(uname -r 2>/dev/null)
KERNEL_VER=$(printf '%s' "$KERNEL_FULL" | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
CHECK_TIME=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)

echo "@META"
emit_kv mod_id "${MOD_ID:-oneplus13t-fix}"
emit_kv mod_name "${MOD_NAME:-OnePlus 13T Fix for OxygenOS}"
emit_kv mod_version "${MOD_VER:-unknown}"
emit_kv mod_version_code "${MOD_CODE:-0}"
emit_kv mod_author "${MOD_AUTHOR:-noxsk}"
emit_kv model "${MODEL:-unknown}"
emit_kv market_name "${MARKET_NAME:-}"
emit_kv prjname "${PRJNAME:-unknown}"
emit_kv display_id "${DISPLAY_ID:-unknown}"
emit_kv oplus_version "${OPLUS_VER:-}"
emit_kv android_version "${ANDROID_VER:-}"
emit_kv slot "${SLOT:-unknown}"
emit_kv kernel_full "${KERNEL_FULL:-unknown}"
emit_kv kernel_version "${KERNEL_VER:-unknown}"
emit_kv check_time "${CHECK_TIME:-}"
emit_kv mountinfo_source "$MOUNTINFO"

# =============================================================================
# 2. Patch Status Checks
# =============================================================================
echo "@CHECKS"

# --- [Signal 1] oplusstanvbk.img ---
NVBK_LINK="/dev/block/bootdevice/by-name/oplusstanvbk${SLOT}"
NVBK_TARGET=""
[ -L "$NVBK_LINK" ] && NVBK_TARGET=$(readlink -fn "$NVBK_LINK" 2>/dev/null)
NVBK_LINK_CTX=$(ls -Zd "$NVBK_LINK" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)
NVBK_DEV_CTX=""
[ -n "$NVBK_TARGET" ] && NVBK_DEV_CTX=$(ls -Zd "$NVBK_TARGET" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)

NVBK_IMG="${MODDIR}/nvbk/oplusstanvbk.img"
NVBK_SIZE=""
NVBK_MD5=""
if [ -f "$NVBK_IMG" ]; then
    NVBK_SIZE=$(ls -lh "$NVBK_IMG" 2>/dev/null | awk '{print $5}')
    NVBK_MD5=$(md5sum "$NVBK_IMG" 2>/dev/null | awk '{print $1}')
fi

NVBK_BACKING=""
for bf in /sys/block/loop*/loop/backing_file; do
    [ -r "$bf" ] || continue
    BF_VAL=$(cat "$bf" 2>/dev/null)
    case "$BF_VAL" in
        *oneplus13t-fix/nvbk/mounted*)
            NVBK_BACKING="$BF_VAL"
            break
            ;;
    esac
done

NVBK_LOG_OK=0
if [ -f "${MODDIR}/post-fs-data.log" ] && grep -q "OK oplusstanvbk: .*-> ${NVBK_TARGET}" "${MODDIR}/post-fs-data.log" 2>/dev/null; then
    NVBK_LOG_OK=1
fi

case "$NVBK_TARGET" in
    *_mod)
        if [ -b "$NVBK_TARGET" ] && { [ -n "$NVBK_BACKING" ] || [ "$NVBK_LOG_OK" -eq 1 ]; }; then
            emit_item "nvbk" "signal" "ok" \
                "基带 NVBK 替换 (oplusstanvbk)" \
                "已挂载 ColorOS 基带 (${NVBK_TARGET##*/})" \
                "目标分区: ${NVBK_LINK};;指向设备: ${NVBK_TARGET};;镜像绑定: ${NVBK_BACKING:-${MODDIR}/nvbk/mounted};;源镜像大小: ${NVBK_SIZE:-未知};;源镜像 MD5: ${NVBK_MD5:-未知};;设备上下文: ${NVBK_DEV_CTX:-未知};;链接上下文: ${NVBK_LINK_CTX:-未知}" \
                ""
        elif [ -b "$NVBK_TARGET" ]; then
            emit_item "nvbk" "signal" "warn" \
                "基带 NVBK 替换 (oplusstanvbk)" \
                "已重定向至 ${NVBK_TARGET##*/}（非本模块镜像）" \
                "目标分区: ${NVBK_LINK};;指向设备: ${NVBK_TARGET};;说明: 未在 loop 后端找到本模块 mounted 文件，可能由其他信号模块接管" \
                "请检查是否同时启用了旧版独立信号模块，建议禁用旧模块避免冲突。"
        else
            emit_item "nvbk" "signal" "fail" \
                "基带 NVBK 替换 (oplusstanvbk)" \
                "软链接指向无效块设备 (${NVBK_TARGET})" \
                "目标分区: ${NVBK_LINK};;指向设备: ${NVBK_TARGET}" \
                "请查看底部启动日志 post-fs-data.log 排查 losetup 挂载错误。"
        fi
        ;;
    *)
        emit_item "nvbk" "signal" "fail" \
            "基带 NVBK 替换 (oplusstanvbk)" \
            "未替换，仍指向原厂分区 (${NVBK_TARGET:-未知})" \
            "目标分区: ${NVBK_LINK};;当前指向: ${NVBK_TARGET:-未找到};;源镜像: ${NVBK_IMG} (${NVBK_SIZE:-缺失})" \
            "请确认模块已启用并重启设备，然后检查底部启动日志。"
        ;;
esac

# --- [Signal 2] SAR regionmark ---
SAR_MARK=$(getprop ro.vendor.oplus.radio.sar_regionmark 2>/dev/null)
if [ -z "$SAR_MARK" ]; then
    emit_item "sar" "signal" "ok" \
        "SAR 区域属性重置" \
        "已置空，解除海外频段/功率限制" \
        "属性名: ro.vendor.oplus.radio.sar_regionmark;;当前值: (空)" \
        ""
else
    emit_item "sar" "signal" "fail" \
        "SAR 区域属性重置" \
        "未置空，当前值为 ${SAR_MARK}" \
        "属性名: ro.vendor.oplus.radio.sar_regionmark;;当前值: ${SAR_MARK}" \
        "请确认 Root 管理器已加载 system.prop 并重启生效。"
fi

# --- [Signal 3] 5G-A Icon Feature Injection ---
STOCK_FEATURE_XML="/my_product/etc/extension/com.oplus.oplus-feature.xml"
HAS_5GA_ICON=0
HAS_NRCA_FLAG=0
if [ -f "$STOCK_FEATURE_XML" ]; then
    grep -q 'oplus.software.radio.icon_nrad_5ga' "$STOCK_FEATURE_XML" 2>/dev/null && HAS_5GA_ICON=1
    grep -q 'oplus.software.radio.nr_nrca_rus_control' "$STOCK_FEATURE_XML" 2>/dev/null && HAS_NRCA_FLAG=1
fi

EXT_DIR_LINE=$(awk '$5 == "/my_product/etc/extension" { line = NR } END { print line + 0 }' "$MOUNTINFO" 2>/dev/null)
EXT_XML_LINE=$(awk '$5 == "/my_product/etc/extension/com.oplus.oplus-feature.xml" { line = NR } END { print line + 0 }' "$MOUNTINFO" 2>/dev/null)
OVERLAY_SHADOW=0
if [ "$EXT_DIR_LINE" -gt 0 ] && [ "$EXT_XML_LINE" -gt 0 ] && [ "$EXT_DIR_LINE" -gt "$EXT_XML_LINE" ]; then
    OVERLAY_SHADOW=1
fi
XML_CTX=$(ls -Zd "$STOCK_FEATURE_XML" 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)

if [ "$HAS_5GA_ICON" -eq 1 ]; then
    OVERLAY_NOTE="无父目录遮蔽"
    [ "$EXT_DIR_LINE" -gt 0 ] && OVERLAY_NOTE="已位于父目录 Overlay 之上 (#${EXT_XML_LINE} > #${EXT_DIR_LINE})"
    emit_item "icon_5ga" "signal" "ok" \
        "5G-A 状态栏图标特性" \
        "已注入 icon_nrad_5ga 特性开关" \
        "配置文件: ${STOCK_FEATURE_XML};;icon_nrad_5ga: 已存在;;挂载状态: ${OVERLAY_NOTE};;SELinux: ${XML_CTX:-未知}" \
        ""
else
    if [ "$OVERLAY_SHADOW" -eq 1 ] || [ "$EXT_DIR_LINE" -gt 0 ]; then
        emit_item "icon_5ga" "signal" "fail" \
            "5G-A 状态栏图标特性" \
            "被父目录 Overlay 遮蔽（未生效）" \
            "配置文件: ${STOCK_FEATURE_XML};;icon_nrad_5ga: 缺失;;父目录 Overlay 序号: #${EXT_DIR_LINE};;文件挂载序号: #${EXT_XML_LINE}" \
            "检测到其他模块在更晚阶段挂载了 /my_product/etc/extension。可点击下方「重新注入 5G-A 特性」或更新至含 post-mount.sh 的版本后重启。"
    else
        emit_item "icon_5ga" "signal" "fail" \
            "5G-A 状态栏图标特性" \
            "未检测到 icon_nrad_5ga 特性" \
            "配置文件: ${STOCK_FEATURE_XML};;icon_nrad_5ga: 缺失;;文件挂载序号: #${EXT_XML_LINE}" \
            "可尝试点击下方「重新注入 5G-A 特性」后重启，或查看启动日志排查。"
    fi
fi

# --- [Signal 4] NR-CA & Live SIM Carrier ---
OP_ALPHA=$(getprop gsm.operator.alpha 2>/dev/null)
NET_TYPE=$(getprop gsm.network.type 2>/dev/null)
SIM_NUM=$(getprop gsm.sim.operator.numeric 2>/dev/null)
CARRIER0=$(getprop sys.carrier_id0 2>/dev/null)
CARRIER1=$(getprop sys.carrier_id1 2>/dev/null)

if [ "$HAS_NRCA_FLAG" -eq 1 ]; then
    emit_item "nrca" "signal" "ok" \
        "NR-CA 多载波聚合 & 运营商" \
        "NR-CA 开关已启用${NET_TYPE:+ · 当前网络 ${NET_TYPE}}" \
        "nr_nrca_rus_control: 已存在;;在网运营商: ${OP_ALPHA:-未读取};;网络制式: ${NET_TYPE:-未读取};;SIM PLMN: ${SIM_NUM:-未读取};;卡槽1配置: ${CARRIER0:-无};;卡槽2配置: ${CARRIER1:-无}" \
        ""
else
    emit_item "nrca" "signal" "warn" \
        "NR-CA 多载波聚合 & 运营商" \
        "未检测到 nr_nrca_rus_control 特性" \
        "nr_nrca_rus_control: 缺失;;在网运营商: ${OP_ALPHA:-未读取};;网络制式: ${NET_TYPE:-未读取};;卡槽1配置: ${CARRIER0:-无};;卡槽2配置: ${CARRIER1:-无}" \
        "建议重新执行 5G-A/NR-CA 特征注入并重启。"
fi

# --- [Signal 5] Legacy Conflicting Signal Modules ---
CONFLICTS=""
for legacy in fix-signal-oneplus13t fix-signal-oneplus13T oneplus13t-fix-signal; do
    if [ -d "/data/adb/modules/${legacy}" ] && [ ! -e "/data/adb/modules/${legacy}/disable" ] && [ ! -e "/data/adb/modules/${legacy}/remove" ]; then
        CONFLICTS="${CONFLICTS:+${CONFLICTS}, }${legacy}"
    fi
done

if [ -z "$CONFLICTS" ]; then
    emit_item "conflict_mod" "signal" "ok" \
        "冲突信号模块检测" \
        "无冲突模块" \
        "扫描目录: /data/adb/modules;;检测项: fix-signal-oneplus13t / oneplus13t-fix-signal;;结果: 未发现冲突" \
        ""
else
    emit_item "conflict_mod" "signal" "warn" \
        "冲突信号模块检测" \
        "发现旧版独立信号模块: ${CONFLICTS}" \
        "冲突模块: ${CONFLICTS}" \
        "信号修补已内置于 oneplus13t-fix，请在 Root 管理器中禁用或卸载上述旧模块后重启。"
fi

# --- [Battery 1] Power Profile (6260 mAh) & Settings Umount Check ---
PP_MOUNTED=0
is_mounted "/odm/etc/power_profile" && PP_MOUNTED=1
PP_XML="/odm/etc/power_profile/power_profile.xml"
PP_CAP=""
if [ -f "$PP_XML" ]; then
    PP_CAP=$(grep 'battery.capacity' "$PP_XML" 2>/dev/null | sed -n 's/.*<item name="battery.capacity">\([^<]*\)<\/item>.*/\1/p' | head -n 1)
fi
KERNEL_FULL_UA=$(cat /sys/class/power_supply/battery/charge_full_design 2>/dev/null)
KERNEL_MAH=""
if [ -n "$KERNEL_FULL_UA" ] && [ "$KERNEL_FULL_UA" -gt 100000 ] 2>/dev/null; then
    KERNEL_MAH="$((KERNEL_FULL_UA / 1000)) mAh"
elif [ -n "$KERNEL_FULL_UA" ]; then
    KERNEL_MAH="${KERNEL_FULL_UA}"
fi

SETTINGS_PID=$(pidof com.android.settings 2>/dev/null | awk '{print $1}')
SETTINGS_VIS="not_running"
SETTINGS_LABEL="设置未运行（打开关于本机后刷新可测）"
if [ -n "$SETTINGS_PID" ] && [ -r "/proc/${SETTINGS_PID}/mountinfo" ]; then
    if awk '$5 == "/odm/etc/power_profile" { found=1; exit } END { exit !found }' "/proc/${SETTINGS_PID}/mountinfo" 2>/dev/null; then
        SETTINGS_VIS="visible"
        SETTINGS_LABEL="可见 (PID ${SETTINGS_PID})"
    else
        SETTINGS_VIS="hidden"
        SETTINGS_LABEL="被 Umount 隐藏 (PID ${SETTINGS_PID})"
    fi
fi

PP_CAP_INT=$(printf '%s' "${PP_CAP:-0}" | cut -d'.' -f1)
if [ "$PP_MOUNTED" -eq 1 ] && [ "${PP_CAP_INT:-0}" -ge 6200 ] 2>/dev/null; then
    if [ "$SETTINGS_VIS" = "hidden" ]; then
        emit_item "power_profile" "battery" "warn" \
            "电池容量配置 (power_profile)" \
            "系统已生效 (${PP_CAP} mAh)，但「设置」被隐藏" \
            "目录挂载: 已挂载 /odm/etc/power_profile;;power_profile 容量: ${PP_CAP} mAh;;内核设计容量: ${KERNEL_MAH:-未读取};;设置应用可见性: ${SETTINGS_LABEL}" \
            "系统底层已按 6260 mAh 计算；若「关于本机」仍显示 5850 mAh，请在 KernelSU/APatch 中对 com.android.settings 关闭「卸载模块」后强停设置重开。"
    else
        SUMMARY_EXTRA=""
        [ "$SETTINGS_VIS" = "visible" ] && SUMMARY_EXTRA=" · 设置应用可见"
        emit_item "power_profile" "battery" "ok" \
            "电池容量配置 (power_profile)" \
            "已生效 (${PP_CAP} mAh${SUMMARY_EXTRA})" \
            "目录挂载: 已挂载 /odm/etc/power_profile;;power_profile 容量: ${PP_CAP} mAh;;内核设计容量: ${KERNEL_MAH:-未读取};;设置应用可见性: ${SETTINGS_LABEL}" \
            ""
    fi
else
    emit_item "power_profile" "battery" "fail" \
        "电池容量配置 (power_profile)" \
        "未生效（当前读取 ${PP_CAP:-未知} mAh）" \
        "目录挂载: $( [ "$PP_MOUNTED" -eq 1 ] && echo '已挂载' || echo '未挂载' );;power_profile 容量: ${PP_CAP:-未知};;内核设计容量: ${KERNEL_MAH:-未读取}" \
        "请确认模块已启用并重启设备，检查 /odm/etc/power_profile 挂载状态。"
fi

# --- [Battery 2] Fastchg 24821 & Silicon-Carbon Tables ---
FC_MOUNTED=0
is_mounted "/odm/firmware/fastchg" && FC_MOUNTED=1
FC_24821=0
[ -d "/odm/firmware/fastchg/24821" ] && FC_24821=1
FC_TABLES=0
for tbl in batt_si_loss_config_table.txt batt_dchg_ctrl_config_table.txt batt_eis_config.txt; do
    [ -f "/odm/firmware/fastchg/${tbl}" ] && FC_TABLES=$((FC_TABLES + 1))
done
FC_CTX=$(ls -Zd /odm/firmware/fastchg 2>/dev/null | grep -o 'u:object_r:[^ ]*' | head -n 1)

if [ "$FC_MOUNTED" -eq 1 ] && [ "$FC_24821" -eq 1 ] && [ "$FC_TABLES" -eq 3 ]; then
    emit_item "fastchg" "battery" "ok" \
        "硅碳电池与快充固件 (fastchg)" \
        "已挂载 24821 快充配置与 3/3 硅碳电池表" \
        "目录挂载: 已挂载 /odm/firmware/fastchg;;机型目录 24821: 存在;;硅碳电池配置表: ${FC_TABLES}/3 (si_loss / dchg_ctrl / eis);;SELinux: ${FC_CTX:-未知}" \
        ""
elif [ "$FC_MOUNTED" -eq 1 ]; then
    emit_item "fastchg" "battery" "warn" \
        "硅碳电池与快充固件 (fastchg)" \
        "已挂载但部分配置文件缺失 (${FC_TABLES}/3)" \
        "目录挂载: 已挂载;;机型目录 24821: $( [ "$FC_24821" -eq 1 ] && echo '存在' || echo '缺失' );;硅碳电池配置表: ${FC_TABLES}/3" \
        "建议重新刷入完整模块包。"
else
    emit_item "fastchg" "battery" "fail" \
        "硅碳电池与快充固件 (fastchg)" \
        "未挂载，仍为原厂 13s (24875) 快充配置" \
        "目录挂载: 未挂载 /odm/firmware/fastchg;;机型目录 24821: $( [ "$FC_24821" -eq 1 ] && echo '存在' || echo '缺失' )" \
        "请确认模块已启用并重启设备。"
fi

# --- [Camera 1] Core Libraries ---
CAM_LIB_DIR=0
CAM_OEM_SO=0
is_odm_patched "/odm/lib64/camera" "/odm/lib64" && CAM_LIB_DIR=1
is_odm_patched "/odm/lib64/hw/camera.oemlayer.so" "/odm/lib64" && CAM_OEM_SO=1
CAM_LIB_OK=$((CAM_LIB_DIR + CAM_OEM_SO))

if [ "$CAM_LIB_OK" -eq 2 ]; then
    emit_item "cam_libs" "camera" "ok" \
        "相机核心库 (lib64)" \
        "2/2 挂载正常" \
        "/odm/lib64/camera: 已挂载;;/odm/lib64/hw/camera.oemlayer.so: 已挂载" \
        ""
elif [ "$CAM_LIB_OK" -gt 0 ]; then
    emit_item "cam_libs" "camera" "warn" \
        "相机核心库 (lib64)" \
        "部分生效 (${CAM_LIB_OK}/2)" \
        "/odm/lib64/camera: $( [ "$CAM_LIB_DIR" -eq 1 ] && echo '已挂载' || echo '未挂载' );;/odm/lib64/hw/camera.oemlayer.so: $( [ "$CAM_OEM_SO" -eq 1 ] && echo '已挂载' || echo '未挂载' )" \
        "部分相机库未挂载，请检查启动日志并重启。"
else
    emit_item "cam_libs" "camera" "fail" \
        "相机核心库 (lib64)" \
        "0/2 未挂载" \
        "/odm/lib64/camera: 未挂载;;/odm/lib64/hw/camera.oemlayer.so: 未挂载" \
        "相机 ODM 库均未挂载，请检查模块是否启用。"
fi

# --- [Camera 2] /odm/etc/camera/* (13 bind/overlay mounts) ---
CAM_CFG_LIST="
/odm/etc/camera/config
/odm/etc/camera/dng
/odm/etc/camera/omoji
/odm/etc/camera/Owl_Algo_model
/odm/etc/camera/CameraHWConfiguration.config
/odm/etc/camera/camera_engmode.xml
/odm/etc/camera/eis_camera.vcfg
/odm/etc/camera/fwk_config.json
/odm/etc/camera/mvg_sat_config.json
/odm/etc/camera/oplus_eis_camera.vcfg
/odm/etc/camera/settings_fdc_lite.txt
/odm/etc/camera/settings_fdc.txt
/odm/etc/camera/vainr_cfg.json
"
CAM_CFG_TOTAL=0
CAM_CFG_OK=0
CAM_CFG_MISSING=""
CAM_MOUNTS_OUT=""

for p in $CAM_CFG_LIST; do
    CAM_CFG_TOTAL=$((CAM_CFG_TOTAL + 1))
    if is_odm_patched "$p" "/odm/etc"; then
        CAM_CFG_OK=$((CAM_CFG_OK + 1))
        CAM_MOUNTS_OUT="${CAM_MOUNTS_OUT}MOUNT	${p}	1
"
    else
        CAM_CFG_MISSING="${CAM_CFG_MISSING:+${CAM_CFG_MISSING}, }${p##*/}"
        CAM_MOUNTS_OUT="${CAM_MOUNTS_OUT}MOUNT	${p}	0
"
    fi
done

if [ "$CAM_CFG_OK" -eq "$CAM_CFG_TOTAL" ]; then
    emit_item "cam_configs" "camera" "ok" \
        "相机配置与算法模型 (etc/camera)" \
        "${CAM_CFG_OK}/${CAM_CFG_TOTAL} 项挂载正常" \
        "已挂载项: ${CAM_CFG_OK}/${CAM_CFG_TOTAL};;包含目录: config / dng / omoji / Owl_Algo_model 及 9 项配置文件" \
        ""
elif [ "$CAM_CFG_OK" -gt 0 ]; then
    emit_item "cam_configs" "camera" "warn" \
        "相机配置与算法模型 (etc/camera)" \
        "部分生效 (${CAM_CFG_OK}/${CAM_CFG_TOTAL})" \
        "已挂载项: ${CAM_CFG_OK}/${CAM_CFG_TOTAL};;未挂载项: ${CAM_CFG_MISSING}" \
        "部分相机配置未挂载，可展开下方明细确认。"
else
    emit_item "cam_configs" "camera" "fail" \
        "相机配置与算法模型 (etc/camera)" \
        "0/${CAM_CFG_TOTAL} 项未挂载" \
        "已挂载项: 0/${CAM_CFG_TOTAL}" \
        "请确认模块已启用并重启设备。"
fi

# --- [Camera 3] Conflicting Traversal Config Mask ---
MASK_PATH="/odm/etc/camera/oplus_camera_algo_traversal_config.json"
MASK_MOUNTED=0
is_mounted "$MASK_PATH" && MASK_MOUNTED=1
MASK_EMPTY=0
[ -f "$MASK_PATH" ] && [ ! -s "$MASK_PATH" ] && MASK_EMPTY=1
MASK_STATE=0

if [ ! -e "$MASK_PATH" ]; then
    MASK_STATE=2
    emit_item "cam_mask" "camera" "ok" \
        "冲突相机配置屏蔽" \
        "原厂系统不含该冲突文件（无需屏蔽）" \
        "目标文件: ${MASK_PATH};;状态: 当前 OxygenOS 版本不存在该冲突文件" \
        ""
elif [ "$MASK_MOUNTED" -eq 1 ] && [ "$MASK_EMPTY" -eq 1 ]; then
    MASK_STATE=1
    emit_item "cam_mask" "camera" "ok" \
        "冲突相机配置屏蔽" \
        "已空文件覆盖 traversal_config" \
        "目标文件: ${MASK_PATH};;挂载状态: 已挂载;;文件大小: 0 B（已屏蔽）" \
        ""
else
    MASK_STATE=0
    emit_item "cam_mask" "camera" "fail" \
        "冲突相机配置屏蔽" \
        "未生效，原厂冲突配置仍处于活动状态" \
        "目标文件: ${MASK_PATH};;挂载状态: $( [ "$MASK_MOUNTED" -eq 1 ] && echo '已挂载' || echo '未挂载' );;是否为空: $( [ "$MASK_EMPTY" -eq 1 ] && echo '是' || echo '否' )" \
        "未屏蔽可能导致部分拍摄模式异常，请检查启动日志。"
fi

# --- [System 1] Device & OOS 15 dtbo Check ---
if [ "$PRJNAME" = "24821" ]; then
    if [ -n "$KERNEL_VER" ] && [ "$(ver_num "$KERNEL_VER")" -ge "$(ver_num "6.6.89")" ]; then
        emit_item "dtbo" "system" "ok" \
            "机型校验 & OOS 15 dtbo 引导" \
            "24821 匹配 · 内核 ${KERNEL_VER} 无需修补 dtbo" \
            "设备项目号: ${PRJNAME} (OnePlus 13T CN);;内核版本: ${KERNEL_FULL};;dtbo 引导补丁: 无需（OOS 16/17 内核 >= 6.6.89）" \
            ""
    else
        emit_item "dtbo" "system" "info" \
            "机型校验 & OOS 15 dtbo 引导" \
            "24821 匹配 · OOS 15 内核 (${KERNEL_VER:-未知}) OTA 后需运行 Action" \
            "设备项目号: ${PRJNAME} (OnePlus 13T CN);;内核版本: ${KERNEL_FULL};;dtbo 引导补丁: 仅在 OOS 15 OTA 更新重启前需要点击模块 Action" \
            "如进行 OxygenOS 15 OTA 更新，请在重启前先点击模块 Action 修补非活动槽位 dtbo。"
    fi
else
    emit_item "dtbo" "system" "warn" \
        "机型校验 & OOS 15 dtbo 引导" \
        "项目号 ${PRJNAME:-未知} 与 24821 不一致" \
        "设备项目号: ${PRJNAME:-未知};;期望值: 24821;;内核版本: ${KERNEL_FULL}" \
        "本模块专为国行一加 13T (PKX110 / 24821) 设计。"
fi

# =============================================================================
# 3. Individual Camera Mount List
# =============================================================================
echo "@CAMERA_MOUNTS"
printf '%s' "$CAM_MOUNTS_OUT"
printf 'MOUNT\t/odm/lib64/camera\t%s\n' "$CAM_LIB_DIR"
printf 'MOUNT\t/odm/lib64/hw/camera.oemlayer.so\t%s\n' "$CAM_OEM_SO"
printf 'MOUNT\t%s\t%s\n' "$MASK_PATH" "$MASK_STATE"

# =============================================================================
# 4. Boot Log
# =============================================================================
echo "@LOG"
if [ -f "${MODDIR}/post-fs-data.log" ]; then
    tail -n 120 "${MODDIR}/post-fs-data.log"
else
    echo "(post-fs-data.log 尚未生成，请重启设备后再查看)"
fi
echo "@END"
