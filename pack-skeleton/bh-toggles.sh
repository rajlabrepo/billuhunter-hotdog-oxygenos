#!/system/bin/sh
# BilluHunter toggles: charge limit, GPU cap, sound control.
# Every feature is OFF / stock by default. Nothing here runs at boot
# unless the user created the charge-limit config file.
# Usage:
#   bh-toggles.sh status
#   bh-toggles.sh charge-limit <50-95|off>   (percent cap, default off)
#   bh-toggles.sh gpu-cap <freq_hz|stock>    (default stock max)
#   bh-toggles.sh sound headphone <L> <R>    (gain -84..20, stock saved)
#   bh-toggles.sh sound mic <gain>           (gain -10..20)
#   bh-toggles.sh sound earpiece <gain>      (gain -10..20)
#   bh-toggles.sh sound reset                (restore saved stock gains)
SYS=${BH_SYSROOT:-/sys}
STATE=${BH_STATE:-/data/local/billuhunter}
mkdir -p "$STATE" 2>/dev/null

die() { echo "bh-toggles: $*" >&2; exit 1; }

find_psy() { # echoes dir with input_suspend + capacity nearby
  for d in "$SYS"/class/power_supply/*; do
    [ -e "$d/input_suspend" ] && { echo "$d"; return 0; }
  done
  return 1
}
battery_capacity() {
  for d in "$SYS"/class/power_supply/*; do
    if [ -e "$d/capacity" ] && [ "$(cat "$d/type" 2>/dev/null)" = "Battery" ]; then
      cat "$d/capacity"; return 0
    fi
  done
  cat "$SYS/class/power_supply/battery/capacity" 2>/dev/null
}
gpu_node() {
  for n in "$SYS"/class/kgsl/kgsl-3d0/max_gpuclk \
           "$SYS"/devices/platform/soc/*/kgsl/kgsl-3d0/max_gpuclk; do
    [ -e "$n" ] && { echo "$n"; return 0; }
  done
  return 1
}
tinymix_bin() {
  for b in "$(command -v tinymix 2>/dev/null)" /vendor/bin/tinymix \
           /system/bin/tinymix; do
    [ -n "$b" ] && [ -x "$b" ] && { echo "$b"; return 0; }
  done
  return 1
}
# Sound: stock wcd934x driver already exposes the same RX/TX volume
# registers as ALSA mixer controls. Verify the control exists before
# writing; never guess-write. Save stock value before first change.
sound_set() { # control value key
  tm=$(tinymix_bin) || die "tinymix not found, sound control unavailable"
  "$tm" controls 2>/dev/null | grep -Fq "$1" \
    || die "mixer control not present: $1 (nothing changed)"
  if [ ! -f "$STATE/sound-stock-$3" ]; then
    "$tm" get "$1" > "$STATE/sound-stock-$3" 2>/dev/null \
      || die "cannot read stock value of $1 (nothing changed)"
  fi
  "$tm" set "$1" "$2" || die "failed to set $1"
  echo "sound: $1 = $2 (stock saved, 'sound reset' restores)"
}

case "$1" in
status)
  psy=$(find_psy) && echo "charge: node $psy/input_suspend = $(cat "$psy/input_suspend" 2>/dev/null), capacity $(battery_capacity)%"
  [ -f "$STATE/charge-limit.conf" ] \
    && echo "charge-limit: ON at $(cat "$STATE/charge-limit.conf")%" \
    || echo "charge-limit: OFF (stock)"
  gn=$(gpu_node) && echo "gpu: $gn = $(cat "$gn" 2>/dev/null)"
  for p in "$SYS"/devices/system/cpu/cpufreq/policy*/schedutil/iowait_boost_enable; do
    [ -e "$p" ] && echo "iowait: $p = $(cat "$p")"
  done
  tinymix_bin >/dev/null && echo "sound: tinymix present" \
    || echo "sound: tinymix NOT found"
  ;;
charge-limit)
  case "$2" in
    off)
      rm -f "$STATE/charge-limit.conf"
      psy=$(find_psy) && echo 0 > "$psy/input_suspend" 2>/dev/null
      echo "charge-limit OFF, input_suspend=0 (stock charging)"
      ;;
    ''|*[!0-9]*) die "usage: charge-limit <50-95|off>" ;;
    *)
      [ "$2" -ge 50 ] && [ "$2" -le 95 ] || die "limit must be 50-95"
      find_psy >/dev/null || die "input_suspend node not found (nothing changed)"
      echo "$2" > "$STATE/charge-limit.conf"
      echo "charge-limit ON at $2% (daemon starts at boot / run: bh-toggles.sh charge-daemon)"
      ;;
  esac
  ;;
charge-daemon) # started by service.sh only if config exists
  [ -f "$STATE/charge-limit.conf" ] || exit 0
  limit=$(cat "$STATE/charge-limit.conf")
  psy=$(find_psy) || exit 0
  trap 'echo 0 > "$psy/input_suspend" 2>/dev/null; exit 0' INT TERM
  while [ -f "$STATE/charge-limit.conf" ]; do
    cap=$(battery_capacity)
    case "$cap" in ''|*[!0-9]*) sleep 60 & wait $!; continue ;; esac
    if [ "$cap" -ge "$limit" ]; then
      echo 1 > "$psy/input_suspend" 2>/dev/null
    elif [ "$cap" -le $((limit - 5)) ]; then
      echo 0 > "$psy/input_suspend" 2>/dev/null
    fi
    sleep 60 & wait $!
  done
  echo 0 > "$psy/input_suspend" 2>/dev/null
  ;;
gpu-cap)
  gn=$(gpu_node) || die "max_gpuclk node not found (nothing changed)"
  case "$2" in
    stock)
      if [ -f "$STATE/gpu-stock" ]; then
        echo "$(cat "$STATE/gpu-stock")" > "$gn" || die "restore failed"
        rm -f "$STATE/gpu-stock"
        echo "gpu-cap OFF, max_gpuclk restored to stock"
      else
        echo "gpu-cap already stock (no saved value)"
      fi
      ;;
    ''|*[!0-9]*) die "usage: gpu-cap <freq_hz|stock>" ;;
    *)
      [ -f "$STATE/gpu-stock" ] || cat "$gn" > "$STATE/gpu-stock"
      echo "$2" > "$gn" || die "failed to write max_gpuclk"
      echo "gpu-cap: max_gpuclk requested $2, now $(cat "$gn") (driver snaps to nearest level)"
      ;;
  esac
  ;;
sound)
  case "$2" in
    headphone)
      case "$3" in ''|*[!0-9-]*) die "usage: sound headphone <L> <R>" ;; esac
      case "$4" in ''|*[!0-9-]*) die "usage: sound headphone <L> <R>" ;; esac
      [ "$3" -ge -84 ] && [ "$3" -le 20 ] || die "headphone gain must be -84..20"
      [ "$4" -ge -84 ] && [ "$4" -le 20 ] || die "headphone gain must be -84..20"
      sound_set "RX1 Digital Volume" "$3" rx1
      sound_set "RX2 Digital Volume" "$4" rx2
      ;;
    mic)
      case "$3" in ''|*[!0-9-]*) die "usage: sound mic <gain>" ;; esac
      [ "$3" -ge -10 ] && [ "$3" -le 20 ] || die "mic gain must be -10..20"
      sound_set "TX7 Digital Volume" "$3" tx7
      ;;
    earpiece)
      case "$3" in ''|*[!0-9-]*) die "usage: sound earpiece <gain>" ;; esac
      [ "$3" -ge -10 ] && [ "$3" -le 20 ] || die "earpiece gain must be -10..20"
      sound_set "RX0 Digital Volume" "$3" rx0
      ;;
    reset)
      tm=$(tinymix_bin) || die "tinymix not found"
      for k in rx1 rx2 tx7 rx0; do
        [ -f "$STATE/sound-stock-$k" ] || continue
        case "$k" in
          rx1) c="RX1 Digital Volume" ;; rx2) c="RX2 Digital Volume" ;;
          tx7) c="TX7 Digital Volume" ;; rx0) c="RX0 Digital Volume" ;;
        esac
        "$tm" set "$c" "$(cat "$STATE/sound-stock-$k")" \
          && rm -f "$STATE/sound-stock-$k" && echo "sound: $c restored"
      done
      ;;
    *) die "usage: sound headphone|mic|earpiece|reset" ;;
  esac
  ;;
*) die "usage: bh-toggles.sh status|charge-limit|gpu-cap|sound" ;;
esac
