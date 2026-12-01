#!/system/bin/sh

MODDIR=${0%/*}

FILE="$MODDIR/dtbo.img"
BOOT_PART="/dev/block/bootdevice/by-name/boot"
DTBO_PART="/dev/block/bootdevice/by-name/dtbo"

sleep_pause() {
    # APatch and KernelSU need a brief pause so output stays readable,
    # except under KSU_NEXT or MMRL which keep the terminal open.
    if [ -z "$MMRL" ] && [ -z "$KSU_NEXT" ] && { [ "$KSU" = "true" ] || [ "$APATCH" = "true" ]; }; then
        sleep 6
    fi
}

version() { echo "$@" | awk -F. '{ printf("%d%03d%03d%03d\n", $1,$2,$3,$4); }'; }

# Get the active slot suffix (e.g., _a or _b)
ACT=$(getprop ro.boot.slot_suffix)

# Determine the non-active slot suffix
if [ "$ACT" = "_a" ]; then
    NONACT="_b"
else
    NONACT="_a"
fi

# Ensure the inactive dtbo partition is read-only (blockdev --getro should return 1)
RO=$(blockdev --getro "${DTBO_PART}${NONACT}" 2>/dev/null || echo 0)
if [ "$RO" -ne 1 ]; then
    echo "!!! Error: No pending OTA reboot."
    echo "!!! Please finish the OTA System Update first (DO NOT click reboot)."
    echo "!!! Note: This bootloop fix is only needed on OxygenOS 15 (kernel < 6.6.89)."
    echo "> Aborting."
    sleep_pause
    exit 1
fi

KERNEL_VERSION=$(grep -aom1 'Linux version [0-9]\.[0-9][0-9]*\.[0-9][0-9]*-android' "${BOOT_PART}${NONACT}" 2>/dev/null | grep -o '[0-9]\.[0-9][0-9]*\.[0-9][0-9]*')

if [ -n "$KERNEL_VERSION" ]; then
    echo "Inactive slot kernel version: $KERNEL_VERSION"
else
    echo "!!! Error: Kernel version not found in boot partition."
    sleep_pause
    exit 1
fi

if [ "$(version "$KERNEL_VERSION")" -ge "$(version "6.6.89")" ]; then
    echo "[+] OxygenOS 16 / 17 (kernel >= 6.6.89) does not require patching dtbo."
    echo "******************************************************"
    echo "[!] You MUST install your root manager (e.g. Magisk/KSU)"
    echo "[!] to Inactive Slot before rebooting."
    echo "******************************************************"
    echo "> Done!"
    sleep_pause
    exit 0
fi

echo "[+] Patching dtbo in Inactive Slot (${NONACT})..."
echo "[!] WARNING: This action modifies the dtbo partition to prevent OxygenOS 15 bootloop."
echo "[!] DO NOT lock the bootloader with a modified dtbo."

if ! dd if="${DTBO_PART}${NONACT}" of="$FILE" bs=1M; then
    echo "!!! Error: Failed to dump dtbo from ${DTBO_PART}${NONACT}."
    sleep_pause
    exit 1
fi

if ! sed -i 's/hmbird/xxbird/g' "$FILE"; then
    echo "!!! Error: sed failed to patch the dtbo image."
    rm -f "$FILE"
    sleep_pause
    exit 1
fi

if ! blockdev --setrw "${DTBO_PART}${NONACT}"; then
    echo "!!! Error: Failed to set ${DTBO_PART}${NONACT} to read-write."
    rm -f "$FILE"
    sleep_pause
    exit 1
fi

if ! dd if="$FILE" of="${DTBO_PART}${NONACT}" bs=1M; then
    echo "!!! Error: Failed to write patched dtbo to ${DTBO_PART}${NONACT}."
    rm -f "$FILE"
    sleep_pause
    exit 1
fi

if ! blockdev --setro "${DTBO_PART}${NONACT}"; then
    echo "!!! Error: Failed to set ${DTBO_PART}${NONACT} back to read-only."
    rm -f "$FILE"
    sleep_pause
    exit 1
fi

rm -f "$FILE"

echo "[+] Successfully modified dtbo in inactive slot."
echo "******************************************************"
echo "[!] You MUST install your root manager (e.g. Magisk/KSU)"
echo "[!] to Inactive Slot before rebooting."
echo "******************************************************"
echo "> Done!"
sleep_pause
