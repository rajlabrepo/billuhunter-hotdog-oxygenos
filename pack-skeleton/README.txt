BilluHunter NetHunter Modules - OnePlus 7T Pro (hotdog)
================================================================
Only for the BUILD-11 gadget kernel (boot-build11-stage2-gadget.img,
OnePlus 7T Pro 'hotdog', crDroid 12.14 Android 16, kernel 4.14.357-perf).
A total of 766 modules, all in ONE place: inside this module's own folder.
This is the CORRECTED FINAL set: BUILD-11's 634 modules + the v3.8 set's
123 carry-forward modules (including the full Bluetooth stack with the
FIX3-patched btusb/btrtl/ath3k, CAN, classic WiFi, RTL-SDR, classic
serial, usbip) + a fresh rebuild of nfsd.ko + 8 new safe-add modules
(pn533, pn533_usb, usbip-vudc, ucan, hid-trace, hid-qvr,
i2c-ch341-usb, spi-ch341-usb) - EVERYTHING from Build 1 to now in a
single set.
Nothing loads at boot. There is no system overlay / second copy.

MANUAL (685) - modules/manual/
  All the gadget/adapter drivers: USB serial, DVB/media, capture, radio,
  HID/input, storage, IrDA, ISDN, legacy wireless, CH343/xr_serial
  backports, etc. Turn them on/off manually:
    sh load-manual.sh <name|all>     (the manager's Action button = all)
    sh unload-manual.sh <name|all>
  If a dependency is needed, it loads automatically behind the scenes.

AUTO (81) - backend/ (+ modules/auto/ symlinks)
  Provider/backend modules - they load automatically as dependencies
  when needed:
    sh nh-auto.sh <feature>
    sh nh-auto.sh load <name>        any auto module by name
  Dependencies always load along with them.

FIRMWARE (417) - system/etc/firmware/
  The drivers' firmware is inside this module. At install time every
  file is checked: if the stock firmware is already on the phone, the
  module's copy is SKIPPED - stock firmware is NEVER overwritten.
  brcmfmac43236b.bin and the mt76 firmware (MT7610U/MT7612U) are
  included in this zip. For the full module-wise firmware accounting,
  see FIRMWARE-DEPENDENCY-REPORT (it is in the BUILD-11 set folder).

The internal WiFi (wlan) module is NOT in this zip - it comes with the
vendor_dlkm flash (the patched vendor image is with the BUILD-11 set).

NOTE: the USB-serial core is now built INTO the kernel image
(BUILD-11 Stage 2) - usbserial.ko is NOT in this zip and is not needed.
The NFS client is also built into the kernel; nfsd.ko (the NFS server)
was freshly rebuilt and is included in this set.
