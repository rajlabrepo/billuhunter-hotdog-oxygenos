#!/system/bin/sh
# BilluHunter Ultimate: Action button = load ALL manual (adapter) modules.
MODDIR=${0%/*}
[ -f "$MODDIR/modules.tsv" ] || MODDIR=.
[ -f "$MODDIR/modules.tsv" ] || MODDIR=/data/adb/modules/billuhunter_nh_modules
sh "$MODDIR/load-manual.sh" all
echo "Manual load attempt finished."
