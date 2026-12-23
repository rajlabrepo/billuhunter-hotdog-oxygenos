# AnyKernel3 Ramdisk Mod Script
# BilluHunter NetHunter Kernel for OnePlus 7T Pro (hotdog), OxygenOS 12.1 F.22
# Author: Billumia

properties() { '
kernel.string=BilluHunter NetHunter Kernel (KernelSU-Next + SuSFS) for OnePlus 7T Pro (hotdog) OxygenOS 12.1 F.22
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
supported.versions=12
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

# ROM assert: OxygenOS only - never flash on crDroid/custom ROM.
# NOTE: F.22 layout unverified (F.18 proof: no vendor_dlkm, wlan in vendor).
ROM_FP=$(getprop ro.build.fingerprint)
case "$ROM_FP" in
  *OnePlus*|*oneplus*|*OxygenOS*|*oxygenos*) ui_print "ROM assert OK: $ROM_FP" ;;
  *) ui_print "ABORT: not OxygenOS ROM ($ROM_FP) - wrong zip for this ROM"; abort ;;
esac
dump_boot
write_boot

# --- Replace matching kernel modules on vendor (OxygenOS has no
# vendor_dlkm per F.18 proof; F.22 layout unverified - verify first) ---
ui_print " "
ui_print "Updating vendor modules..."
SLOT=$(getprop ro.boot.slot_suffix)
VENDOR=""
for p in /dev/block/mapper/vendor$SLOT /dev/block/by-name/vendor$SLOT /dev/block/by-name/vendor /dev/block/bootdevice/by-name/vendor$SLOT; do
  [ -e "$p" ] && VENDOR=$p && break
done
if [ -n "$VENDOR" ]; then
  ui_print "vendor found: $VENDOR"
  mkdir -p /tmp/vendor_mnt
  if mount -o rw $VENDOR /tmp/vendor_mnt 2>/dev/null || mount $VENDOR /tmp/vendor_mnt 2>/dev/null; then
    mount -o remount,rw /tmp/vendor_mnt 2>/dev/null
    mkdir -p /tmp/vendor_mnt/lib/modules
    cp -f $AKHOME/vdlkm/qca_cld3_wlan.ko /tmp/vendor_mnt/lib/modules/qca_cld3_wlan.ko
    cp -f $AKHOME/vdlkm/gspca_main.ko /tmp/vendor_mnt/lib/modules/gspca_main.ko
    chmod 644 /tmp/vendor_mnt/lib/modules/qca_cld3_wlan.ko /tmp/vendor_mnt/lib/modules/gspca_main.ko
    if cmp -s $AKHOME/vdlkm/qca_cld3_wlan.ko /tmp/vendor_mnt/lib/modules/qca_cld3_wlan.ko; then
      ui_print "Modules updated OK (verified)."
    else
      ui_print "WARNING: module copy verify FAILED - WiFi module NOT updated!"
    fi
    sync
    umount /tmp/vendor_mnt
  else
    ui_print "WARNING: could not mount vendor - WiFi module NOT updated!"
  fi
else
  ui_print "WARNING: vendor partition not found - modules NOT updated!"
fi
## end install
