BilluHunter NetHunter Modules - OnePlus 7T Pro (hotdog)
================================================================
Only for the BilluHunter NetHunter kernel on stock OxygenOS 12.1 F.22
(OnePlus 7T Pro 'hotdog', Android 12, kernel 4.14.180-perf+).
Flash the kernel zip first, then install this module zip.
A total of 803 modules, all in ONE place: inside this module's own
folder - the full union set from Build 1 to now, fitted to the stock
OxygenOS kernel. Nothing loads at boot.

MANUAL (717) - modules/manual/
  All the gadget/adapter drivers: USB serial, DVB/media, capture, radio,
  HID/input, storage, IrDA, ISDN, legacy wireless, WiFi adapters
  (rtl8812au/8192eu/8188eu/8188fu, mt76, rtw88), CAN, CH343/xr_serial,
  etc. Turn them on/off manually:
    sh load-manual.sh <name|all>     (the manager's Action button = all)
    sh unload-manual.sh <name|all>
  If a dependency is needed, it loads automatically behind the scenes.

AUTO (86) - backend/ (+ modules/auto/ symlinks)
  Provider/backend modules - they load automatically as dependencies
  when needed:
    sh nh-auto.sh <feature>
    sh nh-auto.sh load <name>        any auto module by name
  Dependencies always load along with them.

FIRMWARE (417) - system/etc/firmware/
  The drivers' firmware is inside this module. At install time every
  file is checked: if the stock firmware is already on the phone, the
  module's copy is SKIPPED - stock firmware is NEVER overwritten.

INTERNAL WIFI (wlan) - system/vendor/lib/modules/qca_cld3_wlan.ko
  The patched internal WiFi driver (monitor mode + frame injection)
  IS in this zip, exactly one copy. OxygenOS has no vendor_dlkm, so
  at boot it is bind-mounted over the stock vendor copy; the stock
  file itself is never modified.

TOGGLES (all OFF / stock by default) - bh-toggles.sh
  Charge limit, GPU cap and sound gain, manual only:
    sh bh-toggles.sh status
    sh bh-toggles.sh charge-limit <50-95|off>   (percent cap)
    sh bh-toggles.sh gpu-cap <freq_hz|stock>    (cap, never OC)
    sh bh-toggles.sh sound headphone <L> <R>    (gain -84..20)
    sh bh-toggles.sh sound mic <gain>           (gain -10..20)
    sh bh-toggles.sh sound earpiece <gain>      (gain -10..20)
    sh bh-toggles.sh sound reset                (stock gains back)
  Stock values are saved before any change and restored by
  off/stock/reset. The charge daemon starts at boot only if a
  charge-limit config exists. Kernel iowait boost node (default ON,
  stock behaviour): policy*/schedutil/iowait_boost_enable
