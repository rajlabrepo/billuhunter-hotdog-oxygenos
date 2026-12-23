#!/system/bin/sh
# BilluHunter: bind host /dev/bus/usb into the Kali chroot for lsusb.
# Guarded: if the real bind already exists, do nothing (never stack).
# Fix 2026-12-23: the old guard grepped the mountpoint only, so the
# empty tmpfs the chroot puts on dev/bus/usb matched and it falsely
# said "already present" - the real bind never happened. Now the
# guard checks mountinfo root field: a bind of /dev/bus/usb has
# root=/bus/usb; the chroot tmpfs has root=/.
CHROOT=/data/local/nhsystem/kali-arm64
[ -d "$CHROOT/dev" ] || CHROOT=/data/local/nhsystem
DEST="$CHROOT/dev/bus/usb"
if awk -v p="$DEST" '$4=="/bus/usb" && $5==p {f=1} END{exit !f}' /proc/self/mountinfo 2>/dev/null; then
  echo "usb bind already present (real /dev/bus/usb bind) - nothing to do"
  exit 0
fi
mkdir -p "$DEST" 2>/dev/null
if mount --bind /dev/bus/usb "$DEST" 2>/dev/null; then
  if awk -v p="$DEST" '$4=="/bus/usb" && $5==p {f=1} END{exit !f}' /proc/self/mountinfo 2>/dev/null; then
    echo "usb bind done and verified: /dev/bus/usb -> $DEST"
  else
    echo "usb bind mounted but verify failed - check mountinfo"
    exit 1
  fi
else
  echo "usb bind failed (chroot dev mount ready? run as root)"
  exit 1
fi
