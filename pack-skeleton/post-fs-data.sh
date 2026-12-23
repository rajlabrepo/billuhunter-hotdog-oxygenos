#!/system/bin/sh
# BilluHunter OxygenOS 12.1 F.22 - QCACLD Option B (2026-12-24)
# F.22 vendor is EROFS read-only and there is no vendor_dlkm, so the
# patched driver cannot be copied into vendor at flash time. This
# script runs at post-fs-data, before the vendor init "on boot"
# trigger that insmods /vendor/lib/modules/qca_cld3_wlan.ko, and
# bind-mounts the patched file over the stock path. Rollback is
# disabling/removing this module; vendor itself is never modified.
# English only (release rule).

MODDIR=${0%/*}
SRC=$MODDIR/system/vendor/lib/modules/qca_cld3_wlan.ko
DST=/vendor/lib/modules/qca_cld3_wlan.ko
LOGDIR=/data/local/billuhunter-logs
LOG=$LOGDIR/qcacld-optionb.log
mkdir -p $LOGDIR
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') qcacld-optionb: $*" >> $LOG; }

log "=== start (pid $$) ==="
if [ ! -f "$SRC" ]; then
  log "FAIL: patched driver missing in module: $SRC - stock driver will load"
  exit 0
fi
if [ ! -f "$DST" ]; then
  log "FAIL: stock driver path missing: $DST - nothing bound"
  exit 0
fi
log "hash before bind: src=$(md5sum $SRC 2>/dev/null | cut -d' ' -f1) dst=$(md5sum $DST 2>/dev/null | cut -d' ' -f1)"
log "label before bind: src=$(ls -Z $SRC 2>/dev/null) dst=$(ls -Z $DST 2>/dev/null)"

# SELinux: the bind-mounted file keeps the source label. Stock vendor
# modules carry the default vendor label; a system_data_file label
# would be denied for init insmod. Set it before binding.
chcon u:object_r:vendor_file:s0 "$SRC" >> $LOG 2>&1 \
  && log "chcon vendor_file OK" \
  || log "FAIL: chcon vendor_file failed - insmod may be denied, check avc"
chmod 644 "$SRC" 2>/dev/null

if grep -q " $DST " /proc/self/mountinfo; then
  log "already bound - checking hash only"
else
  if mount -o bind "$SRC" "$DST" >> $LOG 2>&1; then
    log "bind OK: $SRC -> $DST"
    BB=/data/adb/ksu/bin/busybox
    [ -x $BB ] && $BB mount --make-private "$DST" >> $LOG 2>&1 \
      && log "bind made private" \
      || log "WARN: make-private skipped/failed"
  else
    log "FAIL: bind mount failed - stock driver will load, Wi-Fi monitor/injection NOT active"
    exit 0
  fi
fi

AFTER=$(md5sum $DST 2>/dev/null | cut -d' ' -f1)
SRC_MD5=$(md5sum $SRC 2>/dev/null | cut -d' ' -f1)
if [ "$AFTER" = "$SRC_MD5" ]; then
  log "SUCCESS: patched driver in place before vendor insmod (md5 $AFTER)"
else
  log "FAIL: hash after bind mismatch dst=$AFTER src=$SRC_MD5 - stock driver may load"
fi
log "label after bind: $(ls -Z $DST 2>/dev/null)"
log "=== end ==="
exit 0
