#!/system/bin/sh
ui_print " "
ui_print "████  ███ █    █    █   █ █   █ █   █ █   █ █████ ████ ████"
ui_print "█   █  █  █    █    █   █ █   █ █   █ ██  █   █   █    █   █"
ui_print "████   █  █    █    █   █ █████ █   █ █ █ █   █   ███  ████"
ui_print "█   █  █  █    █    █   █ █   █ █   █ █  ██   █   █    █  █"
ui_print "████  ███ ████ ████  ███  █   █  ███  █   █   █   ████ █   █"
ui_print " "
ui_print "          K E R N E L   M O D U L E S"
ui_print " "
ui_print "          by Billumia"
ui_print "          OnePlus 7T Pro (hotdog)"
ui_print " "
# BilluHunter NetHunter Modules - install-time setup only. Nothing runs at boot.
# v2: folds the live phone fixes into the install, idempotently:
#  1) Bluebinder exec-name fix: real binary lives at
#     /usr/lib/bluebinder-exec/bluebinder (exact name "bluebinder", so the
#     NetHunter app's pidof/pkill checks work) and /usr/sbin/bluebinder is
#     the universal-link wrapper (loads vhci/deps via nh-auto, then execs it).
#     The previous /usr/sbin/bluebinder is kept as bluebinder.wrapper-bak;
#     an existing bluebinder.real is never deleted.
#  2) Kismet universal wrapper: real binary at /usr/lib/kismet-exec/kismet
#     (exact name "kismet"), /usr/bin/kismet is the wrapper that runs the
#     nh-auto "kismet" prep (monitor mode) and "kismet-restore" on exit.
#  3) start-kismet launcher is restored only if missing.
#  4) Firmware (v3): the drivers' firmware ships inside this module under
#     system/etc/firmware/ and reaches the kernel firmware loader through
#     the normal KernelSU system overlay (/system/etc/firmware is the same
#     as /etc/firmware, a standard loader search path). At install time any
#     bundled file that already exists on the device is dropped from the
#     module, so the module never shadows stock firmware. Removing the
#     module removes all of it. No boot scripts are added.
# Chroot root: live phone uses /data/local/nhsystem/kali-arm64 (the old
# customize.sh pointed at /data/local/nhsystem, which does not exist on the
# phone - both are tried, first match wins).
# --- Verbose install log (v3.4, user order 2026-12-02) ---
# The framework has already extracted the zip's entire payload into
# $MODPATH. The loops below count and print those actual installed files
# one by one - there is no pre-written fake list: a line is printed for
# exactly the file that is actually in $MODPATH, in that same order.
NAUTO=0
NMAN=0
NBACK=0
NROOT=0
FWKEPT=0
FWSKIP=0
if [ -n "$MODPATH" ] && [ -d "$MODPATH/modules" ]; then
  ui_print "== Kernel modules (auto): $(find "$MODPATH/modules/auto" \( -type f -o -type l \) 2>/dev/null | wc -l) files =="
  for f in $(find "$MODPATH/modules/auto" \( -type f -o -type l \) 2>/dev/null | sort); do
    ui_print "- Installing: ${f#$MODPATH/}"
    NAUTO=$((NAUTO+1))
  done
  ui_print " "
  ui_print "== Kernel modules (manual): $(find "$MODPATH/modules/manual" -type f 2>/dev/null | wc -l) files =="
  for f in $(find "$MODPATH/modules/manual" -type f 2>/dev/null | sort); do
    ui_print "- Installing: ${f#$MODPATH/}"
    NMAN=$((NMAN+1))
  done
  ui_print " "
  ui_print "== Backend files: $(find "$MODPATH/backend" -type f 2>/dev/null | wc -l) files =="
  for f in $(find "$MODPATH/backend" -type f 2>/dev/null | sort); do
    ui_print "- Installing: ${f#$MODPATH/}"
    NBACK=$((NBACK+1))
  done
  ui_print " "
  ui_print "== Root scripts / setup files =="
  for name in customize.sh module.prop service.sh post-fs-data.sh action.sh nh-auto.sh nh-launcher.sh load-manual.sh unload-manual.sh usb-bind.sh README.txt links.tsv modules.tsv deps.tsv launcher-table.tsv; do
    if [ -f "$MODPATH/$name" ]; then
      ui_print "- Installing: $name"
      NROOT=$((NROOT+1))
    fi
  done
  ui_print " "
fi

CHROOT=""
for c in /data/local/nhsystem/kali-arm64 /data/local/nhsystem; do
  if [ -d "$c/usr" ]; then CHROOT="$c"; break; fi
done

is_elf() {
  [ -f "$1" ] || return 1
  [ "$(dd if="$1" bs=4 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "7f454c46" ]
}

if [ -n "$CHROOT" ]; then
  # --- Bluebinder ---
  BB="$CHROOT/usr/sbin/bluebinder"
  BBEXEC="$CHROOT/usr/lib/bluebinder-exec"
  if [ -e "$BB" ]; then
    mkdir -p "$BBEXEC" 2>/dev/null
    if [ ! -f "$BBEXEC/bluebinder" ]; then
      if is_elf "$BB.real"; then
        cp "$BB.real" "$BBEXEC/bluebinder" 2>/dev/null
      elif is_elf "$BB"; then
        cp "$BB" "$BBEXEC/bluebinder" 2>/dev/null
      fi
      chmod 755 "$BBEXEC/bluebinder" 2>/dev/null
    fi
    if [ -f "$BBEXEC/bluebinder" ] && ! grep -q "bluebinder-exec" "$BB" 2>/dev/null; then
      [ -f "$BB.wrapper-bak" ] || cp "$BB" "$BB.wrapper-bak" 2>/dev/null
      cat > "$BB" <<'BBWRAP'
#!/bin/sh
# BilluHunter universal link (nh-run): one wrapper for every linked tool.
# Bluebinder variant: exec target keeps the exact name "bluebinder" so the
# NetHunter app checks (pidof bluebinder / pkill bluebinder) can see it.
SELF=$(basename "$0")
ROOT=/proc/1/root/data/adb/modules/billuhunter_nh_modules
ROW=$(grep "^$SELF " $ROOT/links.tsv 2>/dev/null)
FEAT=$(printf "%s" "$ROW" | cut -d" " -f2)
SVCS=$(printf "%s" "$ROW" | cut -d" " -f3)
for s in $(printf "%s" "$SVCS" | tr "," " "); do
  [ "$s" = "-" ] && break
  service "$s" start >/dev/null 2>&1
done
if [ -n "$FEAT" ] && [ "$FEAT" != "-" ]; then
  sh $ROOT/nh-auto.sh "$FEAT" >/dev/null 2>&1
fi
exec /usr/lib/bluebinder-exec/bluebinder "$@"
BBWRAP
      chmod 755 "$BB" 2>/dev/null
      ui_print "- Bluebinder universal link + exec-name fix installed"
    fi
  fi

  # --- Kismet ---
  KB="$CHROOT/usr/bin/kismet"
  KEXEC="$CHROOT/usr/lib/kismet-exec"
  if [ -e "$KB" ]; then
    mkdir -p "$KEXEC" 2>/dev/null
    if [ ! -f "$KEXEC/kismet" ]; then
      if is_elf "$KB"; then
        cp "$KB" "$KEXEC/kismet" 2>/dev/null
      fi
      chmod 755 "$KEXEC/kismet" 2>/dev/null
    fi
    if [ -f "$KEXEC/kismet" ] && ! grep -q "kismet-exec" "$KB" 2>/dev/null; then
      cat > "$KB" <<'KMWRAP'
#!/bin/sh
# BilluHunter universal link (nh-run): one wrapper for every linked tool.
# Kismet variant: on start, read links.tsv and run the feature prep via the
# universal loader (nh-auto.sh "kismet" = QCACLD global monitor: svc wifi
# disable, con_mode=4, channel set first). Run the real kismet as a child;
# when it exits (app Stop / terminal close), restore normal WiFi via
# nh-auto.sh "kismet-restore" (con_mode=0, svc wifi enable).
# Real binary keeps the exact name "kismet" so the NetHunter app's
# pidof/pkill checks keep working: /usr/lib/kismet-exec/kismet.
SELF=$(basename "$0")
ROOT=/proc/1/root/data/adb/modules/billuhunter_nh_modules
ROW=$(grep "^$SELF " $ROOT/links.tsv 2>/dev/null)
FEAT=$(printf "%s" "$ROW" | cut -d" " -f2)
SVCS=$(printf "%s" "$ROW" | cut -d" " -f3)
for s in $(printf "%s" "$SVCS" | tr "," " "); do
  [ "$s" = "-" ] && break
  service "$s" start >/dev/null 2>&1
done
if [ -n "$FEAT" ] && [ "$FEAT" != "-" ]; then
  sh $ROOT/nh-auto.sh "$FEAT" >/dev/null 2>&1
fi
REAL=/usr/lib/kismet-exec/kismet
trap '' HUP
"$REAL" "$@" &
KP=$!
trap "kill $KP 2>/dev/null" TERM INT
wait $KP
RC=$?
if [ -n "$FEAT" ] && [ "$FEAT" != "-" ]; then
  sh $ROOT/nh-auto.sh "$FEAT-restore" >/dev/null 2>&1
fi
exit $RC
KMWRAP
      chmod 755 "$KB" 2>/dev/null
      ui_print "- Kismet universal wrapper installed"
    fi
  fi

  # --- start-kismet launcher (restore only if missing) ---
  SK="$CHROOT/usr/bin/start-kismet"
  if [ ! -f "$SK" ]; then
    cat > "$SK" <<'SKWRAP'
#!/bin/bash

#adaptor=$(ip addr | grep wlan1)
NOW=$(date +"%d%m%y-%H%M%S")
[ ! -d /root/captures ] && mkdir -p /root/captures

f_check_dbus(){
if DBUS=$(pgrep dbus)
then
        echo "Dbus is running: $DBUS"
else
        echo "Dbus is not running. Staring..."
        service dbus start
fi
}

f_kismet(){
    kismet -t Kismet-$NOW.kismet #; --use-gpsd-gps # -t = Title of logfile
}

f_kismetdb_to_kml(){
    # export kml of all wireless data and copy files to sdcard
    kismetdb_to_kml --in /root/captures/Kismet-$NOW.kismet --out "/root/captures/Kismet-$NOW.kml"
}

f_kismetdb_to_kml_advanced(){
    # export kml of all wireless data and copy files to sdcard
    /root/venv/bin/kismet_analyzer_aplist --in "/root/captures/Kismet-$NOW.kismet" --kml --out "/root/captures/Kismet-$NOW.kml"
}

f_kismet_save(){

echo "Copying capture files to /sdcard"
if [ -f "/root/captures/Kismet-$NOW.kml" ]; then
    [ ! -d "/sdcard/kismet_captures" ] && mkdir "/sdcard/kismet_captures"
    cp "/root/captures/Kismet-$NOW.kml*" "/sdcard/kismet_captures/"
    echo "Successfully copied the result to /sdcard/kismet_captures"
else
    echo "No results to copy!"
fi
sleep 3

# option to erase files
read -p "Would you like to secure erase all Kismet session files in /captures folder inside chroot? (y/n): " ERASEKISMET
if [ "$ERASEKISMET" == "y" ]; then
    echo "Removing capture files..."
    wipe -f -i -r /root/captures/Kismet-*
fi
}

f_cleanup(){
pkill gpsd
pkill socat
rm -f /tmp/gps_out
rm -f /tmp/gps
}

sleep 5

#  She packed my bags last night pre-flight
#  Zero hour nine a.m.

f_check_dbus

#  And I think it's gonna be a long long time...

f_kismet
if [ -f /root/venv/bin/kismet_analyzer_aplist ]; then
     echo "Using kismet_analyzer to export results with more details"
     f_kismetdb_to_kml_advanced
else f_kismetdb_to_kml
fi
f_kismet_save

# Till touch down brings me round again to find

f_cleanup
SKWRAP
    chmod 755 "$SK" 2>/dev/null
    ui_print "- start-kismet launcher restored"
  fi
fi

# --- Firmware skip-if-exists (v3) ---
# Runs at install time, while the module overlay is NOT yet mounted, so the
# paths below are the device's real firmware locations. Any bundled file
# whose relative path already exists on the device is removed from the
# module copy: stock firmware always wins, nothing is ever overwritten or
# shadowed. (Phone inventory checked at build time: zero collisions.)
FWROOT="$MODPATH/system/etc/firmware"
if [ -n "$MODPATH" ] && [ -d "$FWROOT" ]; then
  FWKEPT=0
  FWSKIP=0
  ui_print " "
  ui_print "== Firmware: every file will be checked; stock firmware will never be overwritten =="
  for f in $(find "$FWROOT" -type f 2>/dev/null | sort); do
    rel=${f#$FWROOT/}
    if [ -e "/system/etc/firmware/$rel" ] || [ -e "/vendor/firmware/$rel" ] || [ -e "/odm/firmware/$rel" ]; then
      rm -f "$f" 2>/dev/null
      FWSKIP=$((FWSKIP+1))
      ui_print "- Skip (stock firmware already on phone): system/etc/firmware/$rel"
    else
      FWKEPT=$((FWKEPT+1))
      ui_print "- Installing firmware: system/etc/firmware/$rel"
    fi
  done
  ui_print "- Firmware bundled: $FWKEPT files (system overlay), $FWSKIP skipped (already on device)"
fi

# --- lsusb bake-in (FINAL PACK Phase 6, 2026-12-01; FIX 2026-12-02) ---
# The Phase 3 fix has 2 parts: (1) the udev-less libusb is already
# installed inside the chroot (it persists, it is a file); (2) the
# /dev/bus/usb bind has to be baked into bootkali_init. The block waits
# in the background for the chroot dev mount and then binds; if anything
# fails it exits silently - the Kali boot will never stop because of it.
# If it is not found, usb-bind.sh (module root) can be run manually.
# REAL VERIFY: after flashing, run `lsusb` in Kali (the adapter must show).
#
# *** THE BHUSB1 BUG AND ITS FIX INSIDE BHUSB1 ITSELF (2026-12-02, LIVE PROOF) ***
# The old BHUSB1 block did NOT have the "if the bind is already in
# place, do not add it again" check. Every new NH terminal shell runs
# bootkali, and every time one MORE bind got added. On the phone
# /proc/mounts grew to 16,542 entries, of which 8,191 were copies of
# this very bind - all mount operations jammed, Zygisk daemon loop,
# screen freeze, storage gone. FIX (on the user's instruction): the
# block name stays BHUSB1, no new block - the guard has been added
# TWICE inside the same BHUSB1 (before the wait + after it). The
# installer first REMOVES the old guard-less block (and the interim
# BHUSB2 block, if present anywhere) - if a .bhbak backup exists, that
# pristine file is restored; otherwise the marker lines are cut out -
# then it appends the fixed BHUSB1.
# usb-bind.sh was already guarded.
BKSCRIPTS=/data/data/com.offsec.nethunter/scripts
for bk in $BKSCRIPTS/bootkali $BKSCRIPTS/bootkali_init; do
  [ -f "$bk" ] || continue
  # Step 1: remove the old block (guard-less BHUSB1 / interim BHUSB2)
  if grep -q "BHUSB" "$bk" 2>/dev/null; then
    if [ -f "$bk.bhbak" ]; then
      cp "$bk.bhbak" "$bk" 2>/dev/null
    fi
    sed -i '/# BHUSB1/,/# BHUSB1 end/d' "$bk" 2>/dev/null
    sed -i '/# BHUSB2/,/# BHUSB2 end/d' "$bk" 2>/dev/null
  fi
  # Step 2: append the fixed BHUSB1 block (only once, with the guard)
  if ! grep -q "BHUSB1" "$bk" 2>/dev/null; then
    [ -f "$bk.bhbak" ] || cp "$bk" "$bk.bhbak" 2>/dev/null
    # If the file does not end with a newline, add one first - otherwise
    # the block sticks to the last line (like 'fi') and the script breaks
    # (this is exactly what happened on bootkali_init on 2026-12-02: 'fi# BHUSB1').
    [ -n "$(tail -c 1 "$bk" 2>/dev/null)" ] && echo "" >> "$bk" 2>/dev/null
    cat >> "$bk" <<'BHUSB'
# BHUSB1 BilluHunter lsusb bake-in (guard fix 2026-12-02): as soon as
# the chroot dev mount is ready, bind the host /dev/bus/usb so that
# lsusb works through the udev-less libusb. GUARD: if the bind is
# already in place, do NOT add it again (this guard was missing in the
# old block - a bind kept getting added on every shell, up to 8,191
# copies). The guard checks twice.
( M=/data/local/nhsystem/kali-arm64
  [ -d $M/dev ] || M=/data/local/nhsystem
  awk -v p="$M/dev/bus/usb" '$4=="/bus/usb" && $5==p {f=1} END{exit !f}' /proc/self/mountinfo 2>/dev/null && exit 0
  i=0
  while [ $i -lt 20 ]; do
    grep -q " $M/dev " /proc/self/mountinfo 2>/dev/null && break
    i=$((i+1)); sleep 2
  done
  awk -v p="$M/dev/bus/usb" '$4=="/bus/usb" && $5==p {f=1} END{exit !f}' /proc/self/mountinfo 2>/dev/null && exit 0
  mkdir -p $M/dev/bus/usb 2>/dev/null
  mount -o bind /dev/bus/usb $M/dev/bus/usb 2>/dev/null
) 2>/dev/null &
# BHUSB1 end
BHUSB
  fi
done

# --- Install summary (v3.7) ---
TOTAL=$((NAUTO + NMAN + NBACK + NROOT + FWKEPT))
ui_print " "
ui_print "====================================="
ui_print "BilluHunter NetHunter Modules - Install Complete"
ui_print "  Kernel modules : $((NAUTO + NMAN)) ($NAUTO auto + $NMAN manual)"
ui_print "  Firmware files : $((FWKEPT + FWSKIP)) ($FWSKIP skipped - already present in stock)"
ui_print "  Backend files  : $NBACK"
ui_print "  Total files    : $TOTAL"
ui_print "  Nothing has been loaded - per the manual rule,"
ui_print "  modules will be loaded one-by-one by you."
ui_print "====================================="
