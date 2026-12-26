#!/system/bin/sh
# ============================================================================
# BilluHunter NetHunter Modules (billuhunter_nh_modules) — service.sh
# FINAL PACK (Phase 6, 2026-12-01; user order 22:01 IST — ek hi zip).
#
# Job: the fwbind boot-bind work now happens from INSIDE this module
# (user's decision 2026-12-01 ~21:10: the final packing is ONE single
# zip; there will be no separate billuhunter_fwbind module - after the
# new zip is flashed, the old separate fwbind module will be removed).
#
# The bind logic below is AS-IS from fwbind-module/service.sh (LIVE PASS
# on the phone: boot-proof 2026-12-01 ~10:19, with MD5 verification).
# There are only 2 new parts, both marked "NEW", both still UNTESTED -
# they will be really verified on the phone only AFTER flashing:
#   (A) a guard that prevents a double-bind if the old fwbind module is active
#   (B) a part that builds the mirror from the module's bundled firmware
#       (system/etc/firmware, 185-file set) if the mirror
#       (/data/local/fwmirror) does not exist - using build-mirror.sh's
#       proven method. The Phase 6 review applied 3 fixes to it (marked
#       FIX-1/2/3 in block B below): stock symlinks were missing from
#       the farm (the root of the 2026-12-01 morning Wi-Fi mistake),
#       the farm count is f+l, and -L is included in the collision check.
#
# FAIL-SAFE (the old rule is retained): if the mirror does not verify,
# the bind does NOT happen and the system stays stock. No kernel module
# is loaded - only 2 bind-mounts.
# ============================================================================

MODDIR=${0%/*}
MIRROR=/data/local/fwmirror
FWORIG=/data/local/fworig
LOGDIR=/data/local/billuhunter-logs
LOG=$LOGDIR/fwbind.log
EXPECT_MD5=62e540665cf25e682864c1ef67b893ba
FWREL=rtlwifi/rtl8188fufw.bin

mkdir -p $LOGDIR
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') nh-fwbind(integrated): $*" >> $LOG; }

log "=== start (pid $$, integrated final-pack) ==="

# --- bh-toggles charge-limit daemon (default OFF/stock) ---
# Runs only if the user created the charge-limit config; otherwise
# nothing starts and charging stays stock. Background, fail-safe in
# bh-toggles.sh restores input_suspend=0 on exit/off.
if [ -f /data/local/billuhunter/charge-limit.conf ] && [ -f "$MODDIR/bh-toggles.sh" ]; then
  log "bh-toggles: charge-limit config present, starting daemon"
  sh "$MODDIR/bh-toggles.sh" charge-daemon >> $LOGDIR/bh-toggles.log 2>&1 &
fi

# --- QCACLD Option B per-boot proof (OxygenOS F.22, 2026-12-24) ---
# Stock F.22 driver is 5.2.022.4J; our patched driver is 5.1-generation.
# If the stock version loaded, the post-fs-data bind missed its window
# and monitor/injection is NOT active - log FAIL loudly, never silent.
QLOG=$LOGDIR/qcacld-optionb.log
qlog() { echo "$(date '+%Y-%m-%d %H:%M:%S') qcacld-optionb-proof: $*" >> $QLOG; }
qi=0
while [ ! -f /sys/module/wlan/version ] && [ $qi -lt 30 ]; do
  sleep 2; qi=$((qi + 1))
done
if [ -f /sys/module/wlan/version ]; then
  QVER=$(cat /sys/module/wlan/version 2>/dev/null)
  case "$QVER" in
    *5.2.022.4J*) qlog "FAIL: STOCK QCACLD loaded ($QVER) - Option B bind missed, monitor/injection NOT active" ;;
    *) qlog "OK: patched QCACLD loaded (version: $QVER)" ;;
  esac
else
  qlog "FAIL: /sys/module/wlan/version missing after wait - wlan driver not loaded, check dmesg/avc"
fi
[ -d /sys/class/net/wlan0 ] && qlog "wlan0 present" || qlog "FAIL: wlan0 missing"

# --- NEW (A): double-bind guard [UNTESTED - to be verified after flashing] ---------
# If the old separate billuhunter_fwbind module is still active, IT will
# do the bind on this boot; binding from two places = risk of conflict.
# Per the user's plan, the old module will be removed after the new zip,
# and then this guard becomes unnecessary on its own.
OLDFWB=/data/adb/modules/billuhunter_fwbind
if [ -d "$OLDFWB" ] && [ ! -f "$OLDFWB/disable" ] && [ ! -f "$OLDFWB/remove" ]; then
  log "SKIP: the old billuhunter_fwbind module is still active - doing nothing this time to prevent a double-bind"
  exit 0
fi

# Wait for /vendor/firmware to appear (max ~60s)
i=0
while [ ! -d /vendor/firmware ] && [ $i -lt 30 ]; do
  sleep 2; i=$((i + 1))
done
if [ ! -d /vendor/firmware ]; then
  log "FAIL: /vendor/firmware does not exist, nothing done"
  exit 0
fi

# Step 1: a view of the originals (fworig) - the mirror's symlinks rest on it.
# IMPORTANT: the fworig bind must be made PRIVATE (via busybox) -
# otherwise shared propagation clones the mirror-bind onto fworig and
# the stock files get stuck in ELOOP (proven live twice on 2026-12-01,
# and the fix is proven too).
BB=/data/adb/ksu/bin/busybox
[ -x $BB ] || BB=""
if ! grep -q " /data/local/fworig " /proc/self/mountinfo; then
  mkdir -p $FWORIG
  if mount -o bind /vendor/firmware $FWORIG >> $LOG 2>&1; then
    log "fworig bound (stock originals safe)"
  else
    log "FAIL: fworig bind did not happen, stopping - the system stays stock"
    exit 0
  fi
fi
if [ -n "$BB" ]; then
  $BB mount --make-private $FWORIG >> $LOG 2>&1 \
    && log "fworig made private (propagation-safe)" \
    || log "WARN: fworig make-private did not happen (busybox failed)"
else
  log "WARN: busybox not found, make-private skipped - the clone risk remains"
fi

# Now check: if the mirror is already bound, stop here (idempotent).
if grep -q "/local/fwmirror /vendor/firmware " /proc/self/mountinfo; then
  log "OK: mirror already bound, nothing done"
  exit 0
fi

# --- NEW (B): if there is no mirror, build it from the module's bundled firmware ---
# [UNTESTED - to be verified after flashing] The method is the same as
# build-mirror.sh: first the stock farm (from fworig), then the NH
# files - on a collision the stock wins (skip+log). If anything fails,
# we will NOT leave the mirror half-built and move towards the bind;
# Step 2's full check will still run after this, and that is the final
# decision.
if [ ! -d $MIRROR ]; then
  NHSRC=$MODDIR/system/etc/firmware
  if [ ! -d "$NHSRC" ]; then
    log "FAIL: no mirror, and no bundled firmware in the module ($NHSRC) either - no bind will happen"
    exit 0
  fi
  log "mirror missing - starting to build it from the bundled firmware (NEW-B, untested)"
  NEW=${MIRROR}.new
  rm -rf $NEW
  mkdir -p $NEW
  ( cd $FWORIG && find . -type d ) | while read -r d; do mkdir -p "$NEW/$d"; done
  ( cd $FWORIG && find . -type f ) | while read -r f; do ln -s "$FWORIG/$f" "$NEW/$f"; done
  # FIX-1 (Phase 6 review): stock SYMLINKS are also needed in the farm -
  # the draft only had -type f, so stock symlinks like
  # WCNSS_qcom_cfg.ini / wlan_mac.bin stayed missing and Step 2's count
  # (f+l) always failed (the bind never happened). In the proven mirror
  # these are DIRECT links just like stock (targets /odm/... and
  # /mnt/vendor/persist/...), so here every stock symlink is recreated
  # with the SAME target.
  ( cd $FWORIG && find . -type l ) | while read -r f; do
    tgt=$(readlink "$FWORIG/$f")
    if [ -n "$tgt" ]; then
      mkdir -p "$NEW/$(dirname "$f")"
      ln -s "$tgt" "$NEW/$f"
    fi
  done
  FARM=$(find $NEW -type l 2>/dev/null | wc -l)
  # FIX-2: the count is like Step 2 (stock files + stock symlinks), not
  # files only - otherwise the farm check would give a false pass.
  STOCKN=$(find $FWORIG \( -type f -o -type l \) 2>/dev/null | wc -l)
  if [ "$FARM" -ne "$STOCKN" ]; then
    log "FAIL: mirror-build farm incomplete ($FARM != $STOCKN) - cleaned up and stopped, no bind will happen"
    rm -rf $NEW
    exit 0
  fi
  ( cd $NHSRC && find . -type f | sed 's|^\./||' ) | while read -r f; do
    # FIX-3: in the collision check, a broken stock symlink also counts
    # as stock (-e alone would miss it and the NH file would take its place).
    if [ -e "$FWORIG/$f" ] || [ -L "$FWORIG/$f" ]; then
      log "mirror-build COLLISION skip (stock won): $f"
    else
      mkdir -p "$NEW/$(dirname "$f")"
      cp "$NHSRC/$f" "$NEW/$f"
      chcon u:object_r:firmware_file:s0 "$NEW/$f" 2>/dev/null
    fi
  done
  mv $NEW $MIRROR
  log "mirror-build done: links=$(find $MIRROR -type l 2>/dev/null | wc -l) files=$(find $MIRROR -type f 2>/dev/null | wc -l) - Step 2's check will now decide"
fi

# BH-FW-REFRESH (Sir order 2026-12-23): an old mirror (185-file set)
# was never refreshed, so 232 of 417 bundled firmware never reached
# the live path. Every boot, add any bundled file missing from the
# mirror (stock still wins collisions; only additions, never removal
# of stock links - fail-safe stays).
NHSRC=$MODDIR/system/etc/firmware
if [ -d "$MIRROR" ] && [ -d "$NHSRC" ]; then
  ADDED=0
  ( cd $NHSRC && find . -type f | sed 's|^\./||' ) | while read -r f; do
    if [ -e "$FWORIG/$f" ] || [ -L "$FWORIG/$f" ]; then
      : # stock wins, already reachable via farm link
    elif [ ! -f "$MIRROR/$f" ]; then
      mkdir -p "$MIRROR/$(dirname "$f")"
      if cp "$NHSRC/$f" "$MIRROR/$f"; then
        chcon u:object_r:firmware_file:s0 "$MIRROR/$f" 2>/dev/null
        log "fw-refresh added: $f"
      else
        log "fw-refresh FAIL copy: $f"
      fi
    fi
  done
  log "fw-refresh done: mirror files=$(find $MIRROR -type f 2>/dev/null | wc -l)"
fi

# Step 2: full check of the mirror. Any single shortcoming = NO bind.
if [ ! -d $MIRROR ]; then
  log "FAIL: mirror $MIRROR does not exist, no bind will happen"
  exit 0
fi
LINKS=$(find $MIRROR -type l 2>/dev/null | wc -l)
STOCK=$(find $FWORIG \( -type f -o -type l \) 2>/dev/null | wc -l)
if [ "$LINKS" -ne "$STOCK" ]; then
  log "FAIL: mirror symlinks $LINKS != stock files $STOCK, no bind will happen"
  exit 0
fi
BROKEN=$(find $MIRROR -type l ! -exec test -e {} \; -print 2>/dev/null | wc -l)
if [ "$BROKEN" -ne 0 ]; then
  log "FAIL: $BROKEN broken symlinks in the mirror, no bind will happen"
  exit 0
fi
ACT=$(md5sum $MIRROR/$FWREL 2>/dev/null | cut -d' ' -f1)
if [ "$ACT" != "$EXPECT_MD5" ]; then
  log "FAIL: mirror $FWREL md5 is wrong ($ACT), no bind will happen"
  exit 0
fi
NHFILES=$(find $MIRROR -type f 2>/dev/null | wc -l)
# BH-FW-REFRESH verify: every bundled firmware must be reachable in
# the mirror (as NH file or stock farm link), else NO bind.
if [ -d "$NHSRC" ]; then
  MISSING=$( ( cd $NHSRC && find . -type f | sed 's|^\./||' ) | while read -r f; do
    [ -e "$MIRROR/$f" ] || [ -L "$MIRROR/$f" ] || echo "$f"
  done | wc -l )
  BUNDLED=$(find $NHSRC -type f 2>/dev/null | wc -l)
  log "fw-verify: bundled=$BUNDLED missing_from_mirror=$MISSING"
  if [ "$MISSING" -ne 0 ]; then
    log "FAIL: $MISSING bundled firmware not in mirror, no bind will happen"
    exit 0
  fi
fi
log "mirror verified: stock_links=$LINKS nh_files=$NHFILES spot_md5=OK"

# Step 2.5: SELinux context fix (the confirmed cure for the 2026-12-01
# Wi-Fi mistake). If the mirror's dirs/symlinks stay in the
# system_data_file context, ueventd gets Permission denied and the
# INTERNAL Wi-Fi's WCNSS_qcom_cfg.ini does not load (wlan0 disappears).
# So on every boot, before the bind, set the dirs+links to the stock
# context vendor_firmware_file. The NH regular files stay firmware_file
# (proven).
chcon u:object_r:vendor_firmware_file:s0 $MIRROR 2>/dev/null
find $MIRROR -type d -exec chcon u:object_r:vendor_firmware_file:s0 {} + 2>/dev/null
find $MIRROR -type l -exec chcon -h u:object_r:vendor_firmware_file:s0 {} + 2>/dev/null
log "context fix: mirror dirs+links vendor_firmware_file set"

# Step 3: bind
if mount -o bind $MIRROR /vendor/firmware >> $LOG 2>&1; then
  ACT2=$(md5sum /vendor/firmware/$FWREL 2>/dev/null | cut -d' ' -f1)
  if [ "$ACT2" = "$EXPECT_MD5" ]; then
    log "SUCCESS: bind live — /vendor/firmware/$FWREL md5 OK"
    if [ -n "$BB" ]; then
      $BB mount --make-private /vendor/firmware >> $LOG 2>&1 \
        && log "vendor bind made private" \
        || log "WARN: vendor bind make-private did not happen (not essential)"
    fi
  else
    log "FAIL: verification failed after the bind ($ACT2) - removing the bind"
    umount /vendor/firmware >> $LOG 2>&1
  fi
else
  log "FAIL: the mirror bind did not happen - the system stays stock"
fi

log "=== end ==="
exit 0
