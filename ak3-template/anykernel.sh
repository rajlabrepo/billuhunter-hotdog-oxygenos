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

# ROM assert: OxygenOS 12.1 F.22 only - never flash on crDroid/custom ROM.
# F.22 verified 2026-12-24: no vendor_dlkm, vendor/odm are EROFS read-only.
ROM_FP=$(getprop ro.build.fingerprint)
ROM_REL=$(getprop ro.build.version.release)
case "$ROM_FP" in
  *OnePlus*|*oneplus*|*OxygenOS*|*oxygenos*) : ;;
  *) ui_print "ABORT: not OxygenOS ROM ($ROM_FP) - wrong zip for this ROM"; abort ;;
esac
if [ "$ROM_REL" != "12" ]; then
  ui_print "ABORT: Android release is '$ROM_REL', need 12 (OxygenOS 12.1 F.22) - wrong zip"
  abort
fi
ui_print "ROM assert OK: $ROM_FP (Android $ROM_REL)"
dump_boot
write_boot

# Kernel zip flashes the kernel ONLY (Option B, 2026-12-24).
# F.22 vendor is EROFS read-only, so copying modules into vendor here
# can only fail - and a warning-only failure would silently leave the
# stock wlan driver against this kernel. The patched QCACLD driver
# ships in the module zip and is bind-mounted over the stock path at
# post-fs-data, before vendor init insmods it. Install the module zip
# from the KernelSU app after flashing this kernel zip.
ui_print " "
ui_print "Kernel flashed. Now install the BilluHunter modules zip"
ui_print "from the KernelSU app (patched Wi-Fi driver is in there)."
## end install
