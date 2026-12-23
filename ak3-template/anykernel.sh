# AnyKernel3 Ramdisk Mod Script
# BilluHunter NetHunter Kernel for OnePlus 7T Pro (hotdog), crDroid Android 16
# Author: Billumia

properties() { '
kernel.string=BilluHunter NetHunter Kernel (KernelSU-Next + SuSFS) for OnePlus 7T Pro (hotdog) crDroid Android 16
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=hotdog
device.name2=OnePlus7TPro
device.name3=HD1910
device.name4=HD1911
device.name5=HD1913
supported.versions=16
supported.patchlevels=
supported.vendorpatchlevels=
'; }

BLOCK=boot
IS_SLOT_DEVICE=1
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=auto

. tools/ak3-core.sh

ui_print " "
ui_print "          B I L L U H U N T E R"
ui_print " "
ui_print "          N E T H U N T E R   K E R N E L"
ui_print " "
ui_print "          by Billumia"
ui_print "          OnePlus 7T Pro (hotdog)"
ui_print " "

dump_boot
write_boot

# --- Replace matching kernel modules on vendor_dlkm (required: stock wlan.ko CRCs do not match this kernel) ---
ui_print " "
ui_print "Updating vendor_dlkm modules..."
SLOT=$(getprop ro.boot.slot_suffix)
VDLKM=""
for p in /dev/block/mapper/vendor_dlkm$SLOT /dev/block/by-name/vendor_dlkm$SLOT /dev/block/by-name/vendor_dlkm /dev/block/bootdevice/by-name/vendor_dlkm$SLOT; do
  [ -e "$p" ] && VDLKM=$p && break
done
if [ -n "$VDLKM" ]; then
  ui_print "vendor_dlkm found: $VDLKM"
  mkdir -p /tmp/vdlkm
  if mount -o rw $VDLKM /tmp/vdlkm 2>/dev/null || mount $VDLKM /tmp/vdlkm 2>/dev/null; then
    mount -o remount,rw /tmp/vdlkm 2>/dev/null
    cp -f $AKHOME/vdlkm/qca_cld3_wlan.ko /tmp/vdlkm/lib/modules/qca_cld3_wlan.ko
    cp -f $AKHOME/vdlkm/gspca_main.ko /tmp/vdlkm/lib/modules/gspca_main.ko
    chmod 644 /tmp/vdlkm/lib/modules/qca_cld3_wlan.ko /tmp/vdlkm/lib/modules/gspca_main.ko
    if cmp -s $AKHOME/vdlkm/qca_cld3_wlan.ko /tmp/vdlkm/lib/modules/qca_cld3_wlan.ko; then
      ui_print "Modules updated OK (verified)."
    else
      ui_print "WARNING: module copy verify FAILED - WiFi module NOT updated!"
    fi
    sync
    umount /tmp/vdlkm
  else
    ui_print "WARNING: could not mount vendor_dlkm - WiFi module NOT updated!"
    ui_print "Flash vendor_dlkm.img via fastboot instead."
  fi
else
  ui_print "WARNING: vendor_dlkm partition not found - modules NOT updated!"
fi
## end install
