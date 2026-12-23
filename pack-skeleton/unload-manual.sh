#!/system/bin/sh
# BilluHunter: unload MANUAL modules by name, dependencies after.
# Usage: unload-manual.sh <name|all>
# Fix 2026-12-23: collect the whole dependency closure first, then
# unload with retry passes - a shared dependency (mac80211 etc.) is
# only removable after every user above it is gone, so one straight
# pass left chains loaded ("in use"). Retry until no progress.
MODDIR=${0%/*}
[ -f "$MODDIR/modules.tsv" ] || MODDIR=.
[ -f "$MODDIR/modules.tsv" ] || MODDIR=/data/adb/modules/billuhunter_nh_modules
norm() { printf "%s" "$1" | tr "-" "_"; }
is_loaded() { grep -q "^$1 " /proc/modules; }
deps_of() {
  while read -r _a _b; do
    if [ "$_a" = "$1" ]; then printf "%s" "$_b"; return 0; fi
  done < "$MODDIR/deps.tsv"
}
CLOSURE=""
collect() { # parent first, then deps (pre-order); dedup
  _n=$(norm "$1")
  case " $CLOSURE " in *" $_n "*) return 0 ;; esac
  case "$_n" in wlan|qca_cld3_wlan) echo "SKIP $_n (internal WiFi, never unload here)"; return 0 ;; esac
  CLOSURE="$CLOSURE $_n"
  _deps=$(deps_of "$_n")
  if [ -n "$_deps" ]; then
    for _d in $(printf "%s" "$_deps" | tr "," " "); do collect "$_d"; done
  fi
}
unload_closure() {
  _pass=0
  while [ $_pass -lt 20 ]; do
    _pass=$((_pass + 1)); _progress=0; _left=""
    for _n in $CLOSURE; do
      if is_loaded "$_n"; then
        if rmmod "$_n" 2>/dev/null; then
          echo "OK   unloaded $_n"; _progress=1
        else
          _left="$_left $_n"
        fi
      fi
    done
    [ -z "$_left" ] && return 0
    [ $_progress -eq 0 ] && break
  done
  for _n in $CLOSURE; do
    is_loaded "$_n" && echo "FAIL unload $_n (still in use by something outside this chain?)"
  done
  return 1
}
if [ $# -lt 1 ]; then echo "Usage: $0 <name|all>"; exit 1; fi
if [ "$1" = "all" ]; then
  # manual only, one closure, retry passes (never bulk force)
  while read -r _a _b _c; do
    [ "$_b" = "manual" ] && collect "$_a"
  done < "$MODDIR/modules.tsv"
  unload_closure
  exit $?
fi
collect "$1"
unload_closure
