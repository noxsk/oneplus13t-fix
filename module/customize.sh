#!/system/bin/sh

PRJNAME=$(getprop ro.boot.prjname)

if [ "$PRJNAME" != "24821" ]; then
  ui_print "! This module is for OnePlus 13T CN (PKX110 / 24821) only."
  ui_print "! DO NOT install this module on other devices!"
  abort "> Aborting..."
fi

# Warn if legacy standalone signal fix modules are still enabled
for legacy in fix-signal-oneplus13t fix-signal-oneplus13T oneplus13t-fix-signal; do
  if [ -d "/data/adb/modules/${legacy}" ] && [ ! -e "/data/adb/modules/${legacy}/disable" ] && [ ! -e "/data/adb/modules/${legacy}/remove" ]; then
    ui_print "!"
    ui_print "! WARNING: Detected active standalone signal module: ${legacy}"
    ui_print "! Signal fix (oplusstanvbk) is now integrated into oneplus13t-fix."
    ui_print "! Please disable or remove '${legacy}' before rebooting to avoid conflicts."
    ui_print "!"
  fi
done
