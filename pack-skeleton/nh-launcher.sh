#!/bin/bash
# nh-launcher.sh — BilluHunter Universal Launcher (DRAFT, 2026-12-01)
# Design: UNIVERSAL-FIX-PLAN Q3 + Phase 4.
# Job: adapter attached -> USB ID -> table row -> firmware check -> deps
#       first, the module after that (one insmod at a time, bulk NEVER)
#       -> interface verify -> MONITOR MODE using the table's method
#       (real only on a --live start; in dry-run just an echo) -> MONITOR
#       OK only after verifying "type monitor" via iw. On stop, first set
#       the interface type back to managed, then unload only those deps
#       that were loaded for this adapter.
#
# SAFETY: the default mode is DRY-RUN - without --live no insmod/rmmod
# actually runs, it is only echoed.
#
# Usage:
#   nh-launcher.sh [--live] start <usb_id|driver-name>
#   nh-launcher.sh [--live] stop  <usb_id|driver-name>
#   nh-launcher.sh status <usb_id|driver-name>
#
# Env overrides:
#   NH_TABLE   (default: the launcher-table.tsv next to this script)
#   NH_MODROOT (default: /data/adb/modules/billuhunter_nh_modules)
#   NH_STATEDIR(default: /data/local/nh-launcher-state, fallback /tmp)
#   NH_FWMIRROR(default: /data/local/fwmirror)

set -u

LIVE=0
if [ "${1:-}" = "--live" ]; then LIVE=1; shift; fi
CMD="${1:-}"
KEY="${2:-}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TABLE="${NH_TABLE:-$SCRIPT_DIR/launcher-table.tsv}"
MODROOT="${NH_MODROOT:-/data/adb/modules/billuhunter_nh_modules}"
STATEDIR="${NH_STATEDIR:-/data/local/nh-launcher-state}"
[ -d /data/local ] || STATEDIR="/tmp/nh-launcher-state"
FWMIRROR="${NH_FWMIRROR:-/data/local/fwmirror}"
FW_PATHS="/vendor/firmware /etc/firmware /odm/firmware /firmware/image /vendor/firmware_mnt/image"

run() {
  # real work only in --live; otherwise just show it
  if [ "$LIVE" = "1" ]; then
    echo "+ $*"
    "$@"
  else
    echo "[DRY-RUN] $*"
    return 0
  fi
}

die() { echo "ERROR: $*" >&2; exit 1; }

[ -n "$CMD" ] && [ -n "$KEY" ] || die "usage: nh-launcher.sh [--live] start|stop|status <usb_id|driver-name>"
[ -f "$TABLE" ] || die "table not found: $TABLE"

# --- Step 1: find the row in the table (by USB ID or driver name) ---
ROW="$(awk -F'\t' -v k="$KEY" '
  $1 ~ "(^|,)" k "(,|$)" {print; exit}
  $2 == k {print; exit}
' "$TABLE")"
[ -n "$ROW" ] || die "no row found in the table: $KEY"

USBIDS="$(echo "$ROW"  | cut -f1)"
DRIVER="$(echo "$ROW"  | cut -f2)"
KOFILE="$(echo "$ROW"  | cut -f3)"
DEPS="$(echo "$ROW"    | cut -f4)"
FWFILES="$(echo "$ROW" | cut -f5)"
METHOD="$(echo "$ROW"  | cut -f6)"
STATUS="$(echo "$ROW"  | cut -f8)"

echo "Adapter : $DRIVER ($KOFILE)"
echo "USB ID  : $USBIDS"
echo "Deps    : $DEPS"
echo "Monitor : $METHOD | Test status: $STATUS"
case "$STATUS" in
  UNTESTED*) echo "NOTE: this adapter is still UNTESTED on real hardware - the launcher will load it, but will NOT claim a PASS." ;;
esac

STATEFILE="$STATEDIR/$DRIVER.state"
IFACEFILE="$STATEDIR/$DRIVER.iface"
MONIFACE=""

is_loaded() { grep -q "^$1 " /proc/modules 2>/dev/null; }

find_ko() {
  # find the module file inside MODROOT (manual first, then auto)
  local f="$1"
  for d in "$MODROOT/modules/manual" "$MODROOT/modules/auto" "$MODROOT"; do
    [ -f "$d/$f" ] && { echo "$d/$f"; return 0; }
  done
  if [ "$LIVE" = "1" ]; then
    find "$MODROOT" -name "$f" 2>/dev/null | head -n1
  else
    echo "$MODROOT/modules/.../$f"
  fi
}

net_ifaces() { ls /sys/class/net 2>/dev/null; }
bt_ifaces()  { ls /sys/class/bluetooth 2>/dev/null | grep '^hci' || true; }

# --- Monitor-mode step (only on start; in dry-run just an echo) ---
# MONIFACE returns the monitor interface name via a global (the same iface or mon0).
monitor_on() {
  local iface="$1"
  MONIFACE=""
  case "$METHOD" in
    not-supported)
      echo "MONITOR SKIP: monitor mode is NOT supported on this driver (table method: not-supported)."
      return 0 ;;
    unknown|UNKNOWN|"")
      echo "MONITOR SKIP: the monitor method is still UNKNOWN - research/test will happen first; monitor will NOT be enabled on a guess."
      return 0 ;;
  esac
  if [ -z "$iface" ]; then
    if [ "$LIVE" = "1" ]; then
      echo "MONITOR FAIL: could not determine the new/external interface - the monitor step was not run."
      return 1
    fi
    iface="wlanN"
    echo "[DRY-RUN] in live mode the interface name is determined from the wlan* difference after the load (placeholder for now: $iface)"
  fi
  case "$METHOD" in
    iw-set-type|vendor-iw)
      run ip link set "$iface" down
      if [ "$LIVE" = "1" ]; then
        local out rc
        echo "+ iw dev $iface set type monitor"
        out="$(iw dev "$iface" set type monitor 2>&1)"; rc=$?
        if [ "$rc" != "0" ]; then
          echo "MONITOR FAIL: iw set type monitor failed (rc=$rc): $out"
          return 1
        fi
        [ -n "$out" ] && echo "$out"
      else
        echo "[DRY-RUN] iw dev $iface set type monitor"
      fi
      run ip link set "$iface" up
      MONIFACE="$iface"
      ;;
    iw-add-mon0)
      local phy=""
      if [ "$LIVE" = "1" ]; then
        phy="$(iw dev "$iface" info 2>/dev/null | awk '/wiphy/{print "phy"$2}')"
      fi
      [ -n "$phy" ] || phy="phyN"
      run iw phy "$phy" interface add mon0 type monitor
      run ip link set mon0 up
      MONIFACE="mon0"
      ;;
    *)
      echo "MONITOR SKIP: table method '$METHOD' was not recognized - the monitor step was not run."
      return 0 ;;
  esac
  # verify: OK only if iw info shows "type monitor"
  if [ "$LIVE" = "1" ]; then
    if iw dev "$MONIFACE" info 2>/dev/null | grep -q "type monitor"; then
      echo "MONITOR OK: $MONIFACE type monitor (iw verify)"
    else
      echo "MONITOR FAIL: 'type monitor' was NOT verified on $MONIFACE."
      return 1
    fi
    echo "$MONIFACE" > "$IFACEFILE"
  else
    echo "[DRY-RUN] verify: MONITOR OK only if iw dev $MONIFACE info shows 'type monitor'; the monitor iface is written into the state file ($IFACEFILE)."
  fi
  return 0
}

# --- before stop: set the monitor interface back to managed ---
monitor_off() {
  [ -f "$IFACEFILE" ] || return 0
  local iface
  iface="$(cat "$IFACEFILE" 2>/dev/null)"
  [ -n "$iface" ] || return 0
  if [ "$LIVE" = "1" ] && [ ! -d "/sys/class/net/$iface" ]; then
    echo "Monitor iface $iface is already gone - restore skipped."
    run rm -f "$IFACEFILE"
    return 0
  fi
  if [ "$iface" = "mon0" ]; then
    run ip link set mon0 down
    run iw dev mon0 del
  else
    if [ "$LIVE" = "1" ]; then
      echo "+ iw dev $iface set type managed"
      iw dev "$iface" set type managed 2>&1 || echo "WARNING: set type managed failed ($iface) - the interface will disappear on its own when the module is unloaded."
    else
      echo "[DRY-RUN] iw dev $iface set type managed"
    fi
    run ip link set "$iface" down
  fi
  run rm -f "$IFACEFILE"
  echo "Monitor restored: $iface (managed/down)"
}

fw_check() {
  # --- Step 2: is the firmware ready or not - check ONLY, no mount ---
  [ "$FWFILES" = "-" ] && { echo "Firmware: this driver does not need any firmware."; return 0; }
  echo "Firmware check:"
  local missing=0 f p found
  for f in $(echo "$FWFILES" | tr ',' ' '); do
    found=""
    for p in $FW_PATHS "$FWMIRROR"; do
      [ -f "$p/$f" ] && { found="$p/$f"; break; }
    done
    if [ -n "$found" ]; then
      echo "  OK      $f  ($found)"
    else
      echo "  MISSING $f  (not found in the fwbind bind/mirror either)"
      missing=1
    fi
  done
  # also just look and report whether the fwbind bind is in place or not
  if grep -qs " /vendor/firmware " /proc/mounts; then
    echo "  fwbind: a bind-mount is in place on /vendor/firmware."
  else
    echo "  fwbind: NO bind-mount on /vendor/firmware (the firmware depends on the STEP A overlay)."
  fi
  [ "$missing" = "1" ] && echo "  WARNING: some firmware is missing - even if the driver loads, the adapter will not work."
  return 0
}

do_start() {
  # for monitor: remember the wlan* list from before the load (the new iface is found from the difference)
  local before_wlans
  before_wlans="$(net_ifaces | grep '^wlan' || true)"
  fw_check
  # list of the modules already loaded (these will NOT be unloaded on stop)
  mkdir -p "$STATEDIR" 2>/dev/null || true
  : > "$STATEFILE.tmp"
  # --- Step 3: deps first, then the module - one by one, never in bulk ---
  local loadlist="" d ko
  [ "$DEPS" != "-" ] && loadlist="$(echo "$DEPS" | tr ',' ' ')"
  for d in $loadlist; do
    ko="$(find_ko "$d.ko")"
    if is_loaded "$d"; then
      echo "SKIP $d (already loaded - will not be written to state)"
    else
      run insmod "$ko" || die "insmod fail: $d"
      echo "$d" >> "$STATEFILE.tmp"
    fi
  done
  local mainmod="${KOFILE%.ko}"
  ko="$(find_ko "$KOFILE")"
  if is_loaded "$mainmod"; then
    echo "SKIP $mainmod (already loaded)"
  else
    run insmod "$ko" || die "insmod fail: $mainmod"
    echo "$mainmod" >> "$STATEFILE.tmp"
  fi
  run mv "$STATEFILE.tmp" "$STATEFILE"
  # --- Step 4: did the interface appear or not - success only after verification ---
  if [ "$LIVE" = "1" ]; then
    local i ok=0
    for i in 1 2 3 4 5 6 7 8 9 10; do
      if net_ifaces | grep -q '^wlan' && [ "$(net_ifaces | grep -c '^wlan')" -ge 2 ]; then ok=1; break; fi
      if [ -n "$(bt_ifaces)" ]; then ok=1; break; fi
      sleep 1
    done
    if [ "$ok" = "1" ]; then
      echo "VERIFY OK: interface appeared - $(net_ifaces | tr '\n' ' ') $(bt_ifaces | tr '\n' ' ')"
    else
      echo "VERIFY FAIL: the module loaded but no new interface appeared - this will NOT be counted as a PASS."
      return 1
    fi
  else
    echo "[DRY-RUN] verify step: after the load, /sys/class/net (wlan*) and /sys/class/bluetooth (hci*) are polled for up to 10s to check for a new interface."
  fi
  # --- Step 4b: monitor mode (using the table's method; real only in --live) ---
  local newiface="" w cands
  if [ "$LIVE" = "1" ]; then
    for w in $(net_ifaces | grep '^wlan' || true); do
      echo "$before_wlans" | grep -qx "$w" || { newiface="$w"; break; }
    done
    if [ -z "$newiface" ]; then
      # no new iface appeared (the module was already loaded) - take the only external iface besides wlan0
      cands="$(net_ifaces | grep '^wlan' | grep -v '^wlan0$' || true)"
      [ "$(printf '%s' "$cands" | grep -c .)" = "1" ] && newiface="$cands"
    fi
  fi
  monitor_on "$newiface" || return 1
  echo "START DONE: $DRIVER"
}

do_stop() {
  # --- Step 5a: first set the monitor interface back to managed (before the module unload) ---
  monitor_off
  # --- Step 5: unload only what was loaded for this adapter, in reverse order ---
  [ -f "$STATEFILE" ] || { echo "No state file ($STATEFILE) - this launcher had not loaded anything, nothing will be unloaded."; return 0; }
  local mods m
  mods="$(tac "$STATEFILE" 2>/dev/null || tail -r "$STATEFILE")"
  for m in $mods; do
    if is_loaded "$m"; then
      run rmmod "$m" || echo "WARNING: rmmod failed: $m (something else may be using it)"
    else
      echo "SKIP $m (not loaded)"
    fi
  done
  run rm -f "$STATEFILE"
  echo "STOP DONE: $DRIVER (only its own modules were unloaded)"
}

do_status() {
  local mainmod="${KOFILE%.ko}"
  if is_loaded "$mainmod"; then echo "$DRIVER: LOADED"; else echo "$DRIVER: NOT loaded"; fi
  [ -f "$STATEFILE" ] && { echo "Launcher state (loaded for this adapter):"; cat "$STATEFILE"; }
  echo "Interfaces: $(net_ifaces | tr '\n' ' ') $(bt_ifaces | tr '\n' ' ')"
}

case "$CMD" in
  start)  do_start ;;
  stop)   do_stop ;;
  status) do_status ;;
  *) die "unknown command: $CMD (start|stop|status)" ;;
esac
