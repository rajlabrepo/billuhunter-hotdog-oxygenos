#!/system/bin/sh
# BilluHunter Ultimate: AUTO (backend) module loader - loads what a feature needs.
# Usage: nh-auto.sh <feature> | nh-auto.sh load <modulename>
# --- shared loader (nh-ultimate) ---
MODDIR=${0%/*}
[ -f "$MODDIR/modules.tsv" ] || MODDIR=.
[ -f "$MODDIR/modules.tsv" ] || MODDIR=/data/adb/modules/billuhunter_nh_modules
norm() { printf "%s" "$1" | tr "-" "_"; }
is_loaded() { grep -q "^$1 " /proc/modules; }
entry_of() { # $1=normname -> "dir file" or empty
  while read -r _a _b _c; do
    if [ "$_a" = "$1" ]; then printf "%s %s" "$_b" "$_c"; return 0; fi
  done < "$MODDIR/modules.tsv"
}
dir_of() { # $1=normname -> manual|auto|""
  while read -r _a _b _c; do
    if [ "$_a" = "$1" ]; then printf "%s" "$_b"; return 0; fi
  done < "$MODDIR/modules.tsv"
}
deps_of() { # $1=normname -> comma list or empty
  while read -r _a _b; do
    if [ "$_a" = "$1" ]; then printf "%s" "$_b"; return 0; fi
  done < "$MODDIR/deps.tsv"
}
VISITED=""
load_mod() { # $1=name (any form) - loads deps first, no-op if already loaded
  _n=$(norm "$1")
  if is_loaded "$_n"; then return 0; fi
  case " $VISITED " in *" $_n "*) return 0 ;; esac
  VISITED="$VISITED $_n"
  _e=$(entry_of "$_n")
  if [ -z "$_e" ]; then return 0; fi # not in this zip (built-in) - nothing to do
  _deps=$(deps_of "$_n")
  if [ -n "$_deps" ]; then
    for _d in $(printf "%s" "$_deps" | tr "," " "); do load_mod "$_d"; done
  fi
  _n=$(norm "$1") # dep recursion clobbers _n/_e - re-derive for this module
  _e=$(entry_of "$_n")
  _dir=$(printf "%s" "$_e" | cut -d" " -f1)
  _file=$(printf "%s" "$_e" | cut -d" " -f2)
  insmod "$MODDIR/modules/$_dir/$_file" 2>/dev/null
  if is_loaded "$_n"; then
    echo "OK   $_n"
  else
    echo "FAIL $_n"
    return 1
  fi
}
# --- end shared loader ---
FEATURES="bluebinder can sdr serial hid bt nfs usbip kismet"
feature_modules() {
  case "$1" in
    bluebinder) echo "hci_vhci" ;;
    can) echo "can can-raw can-bcm can-gw can-isotp vcan slcan can-dev gs_usb peak_usb ems_usb esd_usb2 kvaser_usb mcba_usb usb_8dev mcp251x hi311x hlcan" ;;
    sdr) echo "dvb_usb_v2 dvb-usb-rtl28xxu rtl2832 rtl2832_sdr rtl2830 r820t e4000 fc0012 fc0013 fc2580 msi001 msi2500 si2157 si2168 mn88472 mn88473 mt2060 qt1010 mxl5005s tua9001 hackrf airspy" ;;
    serial) echo "usbserial ftdi_sio pl2303 cp210x ch341 ark3116 belkin_sa cypress_m8 f81232 keyspan mct_u232 ti_usb_3410_5052 cdc-acm option qcserial usb_wwan" ;;
    hid) echo "hidp" ;;
    bt) echo "hci_uart rfcomm bnep hidp" ;;
    nfs) echo "sunrpc lockd grace auth_rpcgss rpcsec_gss_krb5 nfs nfsv2 nfsv3 nfsd" ;;
    usbip) echo "usbip-core usbip-host vhci-hcd" ;;
    *) echo "" ;;
  esac
}
# --- Kismet special feature: no kernel modules; QCACLD global-monitor prep/restore ---
KLOG=/sdcard/BilluHunter-Logs/nh-kismet.log
klog() { mkdir -p /sdcard/BilluHunter-Logs 2>/dev/null; echo "$(date '+%H:%M:%S') $*" >> $KLOG 2>/dev/null; }
asvc() { # Android svc: from chroot use the /proc/1/root chroot-back trick, else direct
  chroot /proc/1/root /system/bin/svc "$@" >/dev/null 2>&1 && return 0
  /system/bin/svc "$@" >/dev/null 2>&1
}
abton() { # Android bluetooth_on setting (1/0) read from the chroot, empty if unknown
  chroot /proc/1/root /system/bin/settings get global bluetooth_on 2>/dev/null
}
hci_up() { hciconfig hci0 2>/dev/null | grep -q "UP RUNNING"; }
start_bluebinder_hal_free() {
  # Bluebinder talks DIRECTLY to the BT HAL (android.hardware.bluetooth@1.0
  # IBluetoothHci via /dev/hwbinder), and that HAL has exactly ONE owner.
  # While Android Bluetooth is ON, com.android.bluetooth owns the HAL, so
  # Bluebinder fails with "Bluetooth binder service failed" and busy-spins
  # at ~99% CPU, leaving hci0 DOWN INIT (proven live 2026-11-28, 3 launches;
  # with Android BT off it starts at ~2% CPU and hci0 comes UP RUNNING by
  # itself with a real BD address). So: remember the Android BT state,
  # switch Android BT off to free the HAL, and let restore switch it back.
  if [ "$(abton)" = "1" ]; then
    echo 1 > /tmp/.nh-kismet-androidbt 2>/dev/null
    asvc bluetooth disable
    sleep 5
    klog "android bt disabled by prep (HAL freed for bluebinder)"
  fi
  service dbus start >/dev/null 2>&1
  service bluetooth start >/dev/null 2>&1
  nohup /usr/sbin/bluebinder >/dev/null 2>&1 &
  echo 1 > /tmp/.nh-kismet-bb 2>/dev/null
  _i=0
  while [ $_i -lt 20 ]; do
    sleep 1
    _i=$((_i + 1))
    if hci_up; then break; fi
  done
  klog "bluebinder started by kismet prep (hci0 up after ${_i}s)"
}
kismet_prep() {
  klog "PREP start con_mode=$(cat /sys/module/wlan/parameters/con_mode 2>/dev/null)"
  iw dev wlan0mon del 2>/dev/null
  asvc wifi disable
  sleep 3
  echo 4 > /sys/module/wlan/parameters/con_mode 2>/dev/null
  sleep 10
  ip link set wlan0 up 2>/dev/null
  sleep 1
  iw dev wlan0 set channel 6 2>/dev/null
  klog "PREP done con_mode=$(cat /sys/module/wlan/parameters/con_mode 2>/dev/null)"
  iw dev >> $KLOG 2>&1
  # hci0 for the Kismet bluetooth datasource. Cases:
  # - hci0 already UP RUNNING: nothing to do.
  # - Bluebinder running but hci0 not UP after a grace wait: it is the
  #   stuck/spinning kind (HAL owned by Android BT) - restart it HAL-free.
  # - hci0 missing / no Bluebinder: fresh HAL-free start.
  # Flag files remember what WE changed, so restore undoes only ours.
  if hci_up; then
    klog "hci0 already UP RUNNING, bluebinder left as-is"
  elif pidof bluebinder >/dev/null 2>&1; then
    _i=0
    while [ $_i -lt 10 ]; do
      sleep 1
      _i=$((_i + 1))
      if hci_up; then break; fi
    done
    if hci_up; then
      klog "hci0 came UP after ${_i}s grace, bluebinder left as-is"
    else
      klog "bluebinder running but hci0 not UP after 10s grace - restarting it HAL-free"
      pkill -x bluebinder 2>/dev/null
      sleep 2
      start_bluebinder_hal_free
    fi
  else
    start_bluebinder_hal_free
  fi
  # Bluebinder creates the vhci hci0 device DOWN; dbus/bluetoothd do not
  # power it on, and Wardriving/Kismet never bring it up. Do it here so
  # the interface is UP RUNNING for the Kismet BT datasource and BT Arsenal.
  if hciconfig hci0 >/dev/null 2>&1; then
    hciconfig hci0 up 2>/dev/null
    sleep 1
  fi
  klog "hci0 state: $(hciconfig hci0 2>/dev/null | head -1)"
  klog "hci0 flags: $(hciconfig hci0 2>/dev/null | sed -n 3p)"
}
kismet_restore() {
  if [ -f /tmp/.nh-kismet-bb ]; then
    rm -f /tmp/.nh-kismet-bb 2>/dev/null
    pkill -x bluebinder 2>/dev/null
    sleep 2
    klog "bluebinder stopped by kismet restore (was started by prep)"
  fi
  if [ -f /tmp/.nh-kismet-androidbt ]; then
    rm -f /tmp/.nh-kismet-androidbt 2>/dev/null
    asvc bluetooth enable
    sleep 3
    klog "android bt re-enabled by restore (prep had disabled it)"
  fi
  klog "RESTORE start con_mode=$(cat /sys/module/wlan/parameters/con_mode 2>/dev/null)"
  echo 0 > /sys/module/wlan/parameters/con_mode 2>/dev/null
  sleep 8
  asvc wifi enable
  sleep 5
  klog "RESTORE done con_mode=$(cat /sys/module/wlan/parameters/con_mode 2>/dev/null)"
  iw dev wlan0 link >> $KLOG 2>&1
}
if [ $# -ge 1 ] && [ "$1" = "kismet" ]; then kismet_prep; exit 0; fi
if [ $# -ge 1 ] && [ "$1" = "kismet-restore" ]; then kismet_restore; exit 0; fi
if [ $# -lt 1 ]; then
  echo "Usage: $0 <feature> | $0 load <modulename>"
  echo "Features: $FEATURES"
  exit 1
fi
if [ "$1" = "load" ]; then
  if [ $# -lt 2 ]; then echo "Usage: $0 load <modulename>"; exit 1; fi
  _n=$(norm "$2")
  _d=$(dir_of "$_n")
  if [ -z "$_d" ]; then echo "ERROR: module not found in this zip: $2"; exit 1; fi
  if [ "$_d" != "auto" ]; then echo "ERROR: $2 is a MANUAL module. Use load-manual.sh $2"; exit 1; fi
  load_mod "$_n"
  exit 0
fi
_mods=$(feature_modules "$1")
if [ -z "$_mods" ]; then
  echo "ERROR: unknown feature: $1"
  echo "Valid features: $FEATURES"
  echo "Or: $0 load <modulename>  (any AUTO module by name)"
  exit 1
fi
for _m in $_mods; do load_mod "$_m"; done
