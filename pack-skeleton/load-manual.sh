#!/system/bin/sh
# BilluHunter Ultimate: load MANUAL modules (WiFi/BT adapters) by name, deps first.
# Usage: load-manual.sh <name|all>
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
if [ $# -lt 1 ]; then
  echo "Usage: $0 <name|all>"
  echo "Manual modules:"
  while read -r _a _b _c; do [ "$_b" = "manual" ] && echo "  $_a"; done < "$MODDIR/modules.tsv"
  exit 1
fi
if [ "$1" = "all" ]; then
  while read -r _a _b _c; do
    [ "$_b" = "manual" ] && load_mod "$_a"
  done < "$MODDIR/modules.tsv"
  exit 0
fi
_n=$(norm "$1")
_d=$(dir_of "$_n")
if [ -z "$_d" ]; then echo "ERROR: module not found in this zip: $1"; exit 1; fi
if [ "$_d" != "manual" ]; then echo "ERROR: $1 is an AUTO (backend) module, not manual. Use nh-auto.sh load $1"; exit 1; fi
load_mod "$_n"
