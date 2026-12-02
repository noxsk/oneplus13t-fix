#!/system/bin/sh
# Runs after all post-fs-data.sh and module overlays (e.g., Hybrid Mount,
# scene_swap_controller) are mounted, and still before Zygote / system_server.
MODDIR=${0%/*}

if [ -f "$MODDIR/patch_5ga.sh" ]; then
    MODDIR="$MODDIR" sh "$MODDIR/patch_5ga.sh" post-mount
fi

if [ -f "$MODDIR/patch_optional.sh" ]; then
    MODDIR="$MODDIR" sh "$MODDIR/patch_optional.sh" post-mount
fi
