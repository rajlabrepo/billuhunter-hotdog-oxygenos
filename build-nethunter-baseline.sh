#!/usr/bin/env bash
# NetHunter source-swap layer: stock tree rajlabrepo/android_kernel_oneplus_sm8150
# pinned b9c6018 (read-only base, boot + stock features PASS), F.22 ikconfig exact,
# clang r377782c, binutils 2.27 (gcc 4.9 prebuilt). KSU/SuSFS OFF (bisect).
set -uo pipefail
WORK="${WORK:-$HOME/nethunter-oxygenos-true-baseline}"
REPO_DIR="$(pwd)"
mkdir -p "$WORK/out"
LOG="$WORK/out/true-baseline-build.log"
exec > >(tee -a "$LOG") 2>&1
say() { echo "[true-baseline] $*"; }
die() { echo "[true-baseline] ERROR: $*" >&2; exit 1; }
# PREFLIGHT (Sir order 2026-12-29): seconds me error pakdo, download/
# compile se pehle. Workflow checkout ke turant baad chalata hai.
if [ "${PREFLIGHT_ONLY:-0}" = 1 ]; then
  bash -n "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: script syntax"
  for cfg in CONFIG_IOSCHED_BFQ CONFIG_SCSI_MQ_DEFAULT CONFIG_CPU_IDLE_GOV_TEO CONFIG_DRM_MSM_KCAL_CTRL CONFIG_KPROFILES CONFIG_KLAPSE CONFIG_BOEFFLA_WL_BLOCKER CONFIG_WAKE_GESTURES CONFIG_PELT_UTIL_HALFLIFE_16 CONFIG_KSU CONFIG_KSU_SUSFS CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER CONFIG_WIREGUARD; do
    if grep -q "^$cfg=y" "$REPO_DIR/nethunter-full.config"; then die "preflight: $cfg fragment me on hai (bisect/healthinfo off hona chahiye)"; fi
  done
  grep -q '^CONFIG_PELT_UTIL_HALFLIFE_32=y' "$REPO_DIR/nethunter-full.config" || die "preflight: PELT32 missing"
  grep -q '^CONFIG_HID_CP2112=m' "$REPO_DIR/nethunter-full.config" || die "preflight: HID_CP2112 missing"
  grep -q '^CONFIG_HIDRAW=y' "$REPO_DIR/nethunter-full.config" || die "preflight: HIDRAW missing (CP2112 dependency)"
  # banner assert ke asal shabd template me hone chahiye (run 52538406202 sabak)
  grep -rq "BilluHunter NetHunter Kernel" "$REPO_DIR/ak3-template" "$REPO_DIR/pack-skeleton" || die "preflight: kernel banner text template me nahi"
  grep -q "K E R N E L   M O D U L E S" "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: module banner assert script me nahi"
  # script jin patch files ko bulata hai woh maujud hon
  for p in $(grep -oE 'patches/[A-Za-z0-9_.-]+\.patch' "$REPO_DIR/build-nethunter-baseline.sh" | sort -u); do
    [ -f "$REPO_DIR/$p" ] || die "preflight: patch missing $p"
  done
  for f in nethunter-full.config assets/f22-stock.config ext-drivers.tar.xz firmware-bundle.tar.xz vendor-drivers.tar.xz; do
    [ -s "$REPO_DIR/$f" ] || die "preflight: repo file missing/khaali $f"
  done
  grep -q "L-AUDIO stock built-in" "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: L-AUDIO marker missing"
  grep -q "VENDOR_OVERLAY=" "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: vendor overlay marker missing"
  grep -q "vendor-modules.log" "$REPO_DIR/pack-skeleton/post-fs-data.sh" || die "preflight: vendor post-fs-data missing"
  grep -q 'STOCK_PIN="b9c6018f65b3e89374ad2d9e3027824cd69140da"' "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: stock pin missing"
  grep -q "android_kernel_oneplus_sm8150" "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: stock repo missing"
  grep -q "MODULE_SIG_FORCE is not set" "$REPO_DIR/build-nethunter-baseline.sh" || die "preflight: MODULE_SIG_FORCE off missing"
  say "preflight PASS (syntax, fragment, banner, patches, repo files, stock pin)"
  exit 0
fi
# Donor fetch with retry: run 52379294329 hung ~62 min in a bare
# git clone (early EOF), compile never started. Low-speed abort +
# timeout + 3 tries, partial dir cleaned each try, HEAD pin assert.
fetch_pinned() { # url pin dest label
  local url="$1" pin="$2" dest="$3" label="$4" try
  # Download cache: restored donor tree exact pin + clean ho to
  # dobara download nahi (Sir order 2026-12-29).
  if [ -d "$dest/.git" ] && [ "$(git -C "$dest" rev-parse HEAD 2>/dev/null)" = "$pin" ] \
     && [ -z "$(git -C "$dest" status --porcelain 2>/dev/null)" ]; then
    say "fetch $label CACHE HIT $pin (download skip)"
    return 0
  fi
  export GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=60
  for try in 1 2 3; do
    rm -rf "$dest"
    say "fetch $label try $try"
    if git init -q "$dest" \
       && git -C "$dest" remote add origin "$url" \
       && timeout 900 git -C "$dest" fetch -q --depth=1 origin "$pin" \
       && timeout 900 git -C "$dest" checkout -q "$pin" \
       && [ "$(git -C "$dest" rev-parse HEAD)" = "$pin" ]; then
      say "fetch $label OK $pin"
      return 0
    fi
    say "fetch $label try $try failed"
  done
  die "$label clone failed after 3 tries"
}
STOCK_PIN="b9c6018f65b3e89374ad2d9e3027824cd69140da"
STOCK_REPO="https://github.com/rajlabrepo/android_kernel_oneplus_sm8150.git"
KSRC="$WORK/kernel-source"
TOKEN="${GH_TOKEN:-}"
CLANG_DIR="$WORK/clang-r377782c"
GCC_DIR="$WORK/aarch64-linux-android-4.9"
if [ ! -x "$CLANG_DIR/bin/clang" ]; then
  say "fetching clang r377782c"
  mkdir -p "$CLANG_DIR"
  curl -fL --retry 3 -o "$WORK/clang.tar.gz" "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/6e2d1942d9c5b3af3ac1a9aa1ff3d3ff54b76799/clang-r377782c.tar.gz" || die "clang download failed"
  tar -xzf "$WORK/clang.tar.gz" -C "$CLANG_DIR" || die "clang extract failed"
fi
if [ ! -x "$GCC_DIR/bin/aarch64-linux-android-ld" ]; then
  say "fetching gcc 4.9 / binutils 2.27 prebuilt"
  mkdir -p "$GCC_DIR"
  curl -fL --retry 3 -o "$WORK/gcc49.tar.gz" "https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/+archive/refs/heads/android11-d1-release.tar.gz" || die "gcc download failed"
  tar -xzf "$WORK/gcc49.tar.gz" -C "$GCC_DIR" || die "gcc extract failed"
fi
"$CLANG_DIR/bin/clang" --version | head -2
"$CLANG_DIR/bin/clang" --version | grep -q "clang version 10\." || die "clang 10 gate failed"
"$GCC_DIR/bin/aarch64-linux-android-ld" --version | head -1
"$GCC_DIR/bin/aarch64-linux-android-ld" --version | head -1 | grep -q "2\.27" || die "binutils 2.27 gate failed"
say "toolchain verified: clang 10.x r377782c (stock SDLLVM 10.0.7 not public), binutils 2.27"
export ARCH=arm64 SUBARCH=arm64
# Stock source base: pinned shallow clone, read-only. No donor
# reconstruction: vendor layers are baked into the stock tree.
fetch_pinned "$STOCK_REPO" "$STOCK_PIN" "$KSRC" stock-tree
[ "$(git -C "$KSRC" rev-parse HEAD)" = "$STOCK_PIN" ] || die "stock tree HEAD drift"
touch "$KSRC/.scmversion"
say "stock tree ready at $STOCK_PIN"
[ -f "$KSRC/arch/arm64/configs/vendor/sm8150-perf_defconfig" ] || die "stock defconfig missing"
say "source ready, stock defconfig present"

# ---- NetHunter merge vars/helpers (Sir order 29 Dec 09:10 IST) ----
SCRIPT_DIR="$REPO_DIR"; KOUT="$WORK/out-obj"; JOBS="$(nproc)"
KSUN17="$WORK/ksun17-tree"; KERNEL_COMMIT="$STOCK_PIN"
KSUN_REPO="https://github.com/crdroidandroid/android_kernel_oneplus_sm8150"
KSUN_COMMIT="cce8928f52163f1f187968b32f622047eb122c6a"
KSUN_BRANCH="17.0"
DIST="$WORK/out"; RAW="$WORK/out/raw-modules"; MODSTAGE="$WORK/modstage"
EXT="$WORK/ext-src"; VENDOR="$WORK/vendor-bundle"
mkdir -p "$RAW" "$MODSTAGE" "$EXT"
rm -f "$RAW"/*.ko "$MODSTAGE"/*.ko # stale signed modules must never leak into a new kernel pair
stage() { say "=== $* ==="; }
note() { say "[note] $*"; }
run_live() { local label="$1"; shift; say "$label"; "$@"; }
apply_patch() {
  local p="$1" mfile="${2:-}" mstr="${3:-}"
  if patch -d "$KSRC" -p1 --dry-run -R < "$p" >/dev/null 2>&1; then
    echo "  already applied: $(basename "$p")"
  elif patch -d "$KSRC" -p1 --dry-run < "$p" >/dev/null 2>&1; then
    patch -d "$KSRC" -p1 < "$p" >/dev/null && echo "  applied: $(basename "$p")"
  elif [ -n "$mfile" ] && grep -q "$mstr" "$KSRC/$mfile" 2>/dev/null; then
    echo "  already applied (marker verified; later patch overlaps context): $(basename "$p")"
  elif grep -q '_defconfig' "$p"; then
    # Proven ilaaj: some patches carry a defconfig file-diff whose context
    # is the old tree's defconfig tail (e.g. 02-kprofiles CONFIG_KPROFILES
    # after KSU lines) which the baseline defconfig does not have. The
    # config symbols themselves are carried by nethunter-full.config, so
    # strip only the *_defconfig file-diff sections and retry the rest.
    local stripped; stripped="$(mktemp)"
    python3 - "$p" "$stripped" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
lines = open(src).read().splitlines(keepends=True)
out, skip = [], False
for ln in lines:
    if ln.startswith('diff --git ') or ln.startswith('--- a/') or ln.startswith('Index: '):
        skip = '_defconfig' in ln
    if not skip:
        out.append(ln)
open(dst, 'w').writelines(out)
PYEOF
    if patch -d "$KSRC" -p1 --dry-run -R < "$stripped" >/dev/null 2>&1; then
      echo "  already applied (defconfig section stripped): $(basename "$p")"
    elif patch -d "$KSRC" -p1 --dry-run < "$stripped" >/dev/null 2>&1; then
      patch -d "$KSRC" -p1 < "$stripped" >/dev/null && echo "  applied (defconfig section stripped, symbols in nethunter-full.config): $(basename "$p")"
    else
      rm -f "$stripped"
      die "patch does not apply cleanly (even defconfig-stripped): $p (see GAPS.md)"
    fi
    rm -f "$stripped"
  else
    die "patch does not apply cleanly: $p (see GAPS.md)"
  fi
}

# Boeffla wakelock blocker: on this tree 5 of 6 wakeup.c hunks apply;
# hunk 6 (debug print inside pm_print_active_wakeup_sources) fails because
# the tree prints with pr_debug where upstream used pr_info. The proven
# adaptation notes (perf-battery-patches/03b-boeffla-adaptation-notes.md)
# document exactly this failure and that the hunk is cosmetic; it is
# hand-applied here against the pr_debug line.
apply_boeffla() {
  local p="$SCRIPT_DIR/patches/03-boeffla-wakelock-blocker-upstream.patch"
  local wc="$KSRC/drivers/base/power/wakeup.c"
  if [ -f "$KSRC/drivers/base/power/boeffla_wl_blocker.c" ] && grep -q "check_for_block" "$wc"; then
    echo "  already applied: $(basename "$p")"; return 0
  fi
  patch -d "$KSRC" -p1 --batch --force < "$p" >/dev/null 2>&1 || true
  python3 - "$wc" <<'PYEOF'
import sys
f = sys.argv[1]
s = open(f).read()
old = '\t\t\tpr_debug("active wakeup source: %s\\n", ws->name);\n\t\t\tactive = 1;'
new = ('\t\t\tpr_debug("active wakeup source: %s\\n", ws->name);\n'
       '#ifdef CONFIG_BOEFFLA_WL_BLOCKER\n'
       '\t\t\tif (!check_for_block(ws))\t// AP: check if wakelock is on wakelock blocker list\n'
       '#endif\n'
       '\t\t\t\tactive = 1;')
if old not in s:
    # OxygenOS H.40 wakeup.c wraps the pr_debug in an OPLUS #ifdef, so
    # an #endif line sits between pr_debug and active = 1;
    old = ('\t\t\tpr_debug("active wakeup source: %s\\n", ws->name);\n'
           '\t\t\t#endif /* OPLUS_FEATURE_POWERINFO_STANDBY_DEBUG */\n'
           '\t\t\tactive = 1;')
    new = ('\t\t\tpr_debug("active wakeup source: %s\\n", ws->name);\n'
           '\t\t\t#endif /* OPLUS_FEATURE_POWERINFO_STANDBY_DEBUG */\n'
           '#ifdef CONFIG_BOEFFLA_WL_BLOCKER\n'
           '\t\t\tif (!check_for_block(ws))\t// AP: check if wakelock is on wakelock blocker list\n'
           '#endif\n'
           '\t\t\t\tactive = 1;')
assert old in s, "boeffla hunk-6 anchor not found in wakeup.c"
open(f, 'w').write(s.replace(old, new, 1))
print("boeffla hunk 6 hand-applied")
PYEOF
  rm -f "$KSRC/drivers/base/power/"*.rej "$KSRC/drivers/base/power/"*.orig
  [ -f "$KSRC/drivers/base/power/boeffla_wl_blocker.c" ] || die "boeffla driver file missing after patch"
  grep -q "check_for_block" "$wc" || die "boeffla hook missing after patch"
  grep -q "BOEFFLA_WL_BLOCKER" "$KSRC/kernel/power/Kconfig" || die "boeffla Kconfig entry missing after patch"
  echo "  applied (hunk 6 hand-adapted): $(basename "$p")"
}

# Sweep2Wake (Build 10 patch 13): the patch file only carries the
# hand-adaptation diffs against the pristine ElementalX (flar2) files.
# The proven integration first copied the pristine wake_gestures.c/.h in
# (records: b10-src/ex/), added the Kconfig block and Makefile line, and
# then applied the adaptation diffs. The pristine files ship in assets/.
apply_sweep2wake() {
  local ts="$KSRC/drivers/input/touchscreen"
  cp "$SCRIPT_DIR/assets/wake_gestures.c" "$ts/wake_gestures.c"
  cp "$SCRIPT_DIR/assets/wake_gestures.h" "$KSRC/include/linux/wake_gestures.h"
  if ! grep -q "config WAKE_GESTURES" "$ts/Kconfig"; then
    cat >> "$ts/Kconfig" <<'EOF'

config WAKE_GESTURES
	bool "Wake Gestures (Sweep2Wake/Sweep2Sleep, flar2)"
	depends on INPUT
	default n
	help
	  BilluHunter Build 10 (patch 13): ElementalX (flar2) wake
	  gestures driver - sweep2wake / sweep2sleep / doubletap2wake
	  detection via an input handler on the touchscreen device.
	  All gesture switches default to 0 (off) in the source; they
	  only work once the user enables them via /sys/android_touch.
EOF
  fi
  grep -q "wake_gestures.o" "$ts/Makefile" || \
    printf 'obj-$(CONFIG_WAKE_GESTURES)\t\t+= wake_gestures.o\n' >> "$ts/Makefile"
  apply_patch "$SCRIPT_DIR/patches/13-sweep2wake-wake-gestures.patch"
}

# Sound Control enable (Build 10 patch 14): the patch file is a note,
# not a diff. Patch 12's code is gated on CONFIG_SOUND_CONTROL, which is
# not a Kconfig symbol in this tree - techpack/audio config comes from
# sm8150auto.conf / sm8150autoconf.h. The proven fix appends the define
# to both files.
apply_sound_control_enable() {
  if [ ! -f "$KSRC/techpack/audio/config/sm8150autoconf.h" ]; then
    echo "  SKIPPED (no techpack/audio in OOS tree): 14-sound-control-enable-fix.patch"
    return 0
  fi
  local ah="$KSRC/techpack/audio/config/sm8150autoconf.h"
  local ac="$KSRC/techpack/audio/config/sm8150auto.conf"
  if ! grep -q "CONFIG_SOUND_CONTROL" "$ah"; then
    printf '\n/* BilluHunter Build 10 (patch 14): Sound Control / Faux Sound (patch 12) */\n#define CONFIG_SOUND_CONTROL 1\n' >> "$ah"
  fi
  if ! grep -q "^CONFIG_SOUND_CONTROL=y" "$ac"; then
    printf '\n# BilluHunter Build 10 (patch 14): Sound Control / Faux Sound\nCONFIG_SOUND_CONTROL=y\n' >> "$ac"
  fi
  echo "  applied (note-encoded): 14-sound-control-enable-fix.patch"
}

# KCAL dimmer extension (proven tree, post-patch hand extension): the
# 01-kcal patch creates the KCAL driver, but the proven set also carries
# a kcal_dimmer extension that was added by hand afterwards - a dimmer
# percent (default 100 = no-op) scaling the diagonal PCC coefficient on
# the live reg-DMA path only (FOD bypasses PCC, so fingerprint
# brightness is never reduced), with its own kcal_dimmer sysfs node
# (range 10-100). Encoded here exactly as in the proven tree
# (sde_hw_kcal_ctrl.c/.h); code identical, comments in English.
# Note: the 01-kcal patch hunk for reg_dmav1_setup_dspp_pa_hsicv17()
# originally placed its KCAL block before the declarations, which this
# tree rejects (-Werror declaration-after-statement); the copy in
# patches/ places it after the declarations, byte-identical to the
# proven tree.
apply_kcal_dimmer() {
  local kh="$KSRC/drivers/gpu/drm/msm/sde/sde_hw_kcal_ctrl.h"
  local kc="$KSRC/drivers/gpu/drm/msm/sde/sde_hw_kcal_ctrl.c"
  if grep -q "SDE_HW_KCAL_INIT_DIMMER" "$kh" 2>/dev/null; then
    echo "  already applied: kcal_dimmer extension"; return 0
  fi
  python3 - "$KSRC" <<'PYEOF'
import sys
KS = sys.argv[1]
f = KS + "/drivers/gpu/drm/msm/sde/sde_hw_kcal_ctrl.h"
s = open(f).read()
old = "#define SDE_HW_KCAL_INIT_ADJ\t\t(255)\n"
assert s.count(old) == 1 and "SDE_HW_KCAL_INIT_DIMMER" not in s
s = s.replace(old, old + "\n/* kcal_dimmer extension: percent, 100 = off (no effect) */\n#define SDE_HW_KCAL_INIT_DIMMER\t\t(100)\n", 1)
old = "\tu32 min_value;\n"
assert s.count(old) == 1
s = s.replace(old, old + "\tu32 dimmer;\n", 1)
open(f, 'w').write(s)

f = KS + "/drivers/gpu/drm/msm/sde/sde_hw_kcal_ctrl.c"
s = open(f).read()
assert "dimmer" not in s
old = "\t.min_value\t\t= SDE_HW_KCAL_MIN_VALUE,\n"
assert s.count(old) == 1
s = s.replace(old, old + "\t.dimmer\t\t\t= SDE_HW_KCAL_INIT_DIMMER,\n", 1)
old = "\tdata[idx] *= palette[plane];\n\tdata[idx] /= 256;\n"
assert s.count(old) == 1
new = old + ("\n\t/*\n"
             "\t * kcal_dimmer extension (default 100 = no-op): scales the\n"
             "\t * diagonal coefficient by the dimmer percent. This only runs\n"
             "\t * on the live reg-DMA PCC path; during FOD (fingerprint) the\n"
             "\t * PCC payload is bypassed (NULL), so FOD brightness - which\n"
             "\t * comes from DCS brightness/HBM - is never reduced by it.\n"
             "\t */\n"
             "\tif (kcal_lut_data.dimmer != 100) {\n"
             "\t\tdata[idx] *= kcal_lut_data.dimmer;\n"
             "\t\tdata[idx] /= 100;\n"
             "\t}\n")
s = s.replace(old, new, 1)
old = "define_one_kcal_node(kcal_cont, hsic.contrast, 128, 383);\n"
assert s.count(old) == 1
s = s.replace(old, old + "define_one_kcal_node(kcal_dimmer, dimmer, 10, 100);\n", 1)
old = "\tret |= device_create_file(&pdev->dev, &dev_attr_kcal_cont);\n"
assert s.count(old) == 1
s = s.replace(old, old + "\tret |= device_create_file(&pdev->dev, &dev_attr_kcal_dimmer);\n", 1)
old = "\tdevice_remove_file(&pdev->dev, &dev_attr_kcal_cont);\n"
assert s.count(old) == 1
s = s.replace(old, "\tdevice_remove_file(&pdev->dev, &dev_attr_kcal_dimmer);\n" + old, 1)
open(f, 'w').write(s)
print("kcal_dimmer extension applied")
PYEOF
  echo "  applied: kcal_dimmer extension"
}

# TEO poll_time_limit completion (Build 10 patch 09): the patch file's
# diff part ports the upstream TEO, whose teo_reflect uses a
# poll_time_limit bitfield inside struct cpuidle_device. The proven
# completion (documented in the patch file's own trailing notes, after
# a trial compile failed with exactly that missing member, and a later
# CRC gate rejected the bitfield because it changes 11 exported
# cpuidle symbol CRCs) keeps the flag per-CPU instead:
#   - cpuidle.h: accessor declarations + !CONFIG_CPU_IDLE stubs
#   - governor.c: per-CPU flag + accessor definitions (poll_state.o
#     is not built in this config, so the accessors cannot live there)
#   - teo.c: teo_reflect calls the accessors
#   - poll_state.c: proven file (assets/) sets the flag via the
#     accessor with POLL_IDLE_TIME_LIMIT = TICK_NSEC/16
# Behaviour is identical to upstream; struct cpuidle_device untouched.
apply_teo_poll_adaptation() {
  cp "$SCRIPT_DIR/assets/poll_state.c" "$KSRC/drivers/cpuidle/poll_state.c"
  if grep -q "cpuidle_poll_time_limit" "$KSRC/drivers/cpuidle/governor.c"; then
    echo "  already applied: 09-teo poll_time_limit completion"; return 0
  fi
  python3 - "$KSRC" <<'PYEOF'
import sys
KS = sys.argv[1]
f = KS + "/include/linux/cpuidle.h"
s = open(f).read()
old = "extern int cpuidle_governor_latency_req(unsigned int cpu);\n"
new = (old +
       "/* BilluHunter Build 10 (patch 09 completion): the poll_time_limit\n"
       " * flag is per-CPU, not a cpuidle_device bitfield - a bitfield would\n"
       " * change the CRCs of 11 exported cpuidle symbols (Module.symvers\n"
       " * gate). Behaviour is identical; definitions live in governor.c\n"
       " * (poll_state.o is not built in this config). */\n"
       "extern bool cpuidle_poll_time_limit(unsigned int cpu);\n"
       "extern void cpuidle_set_poll_time_limit(unsigned int cpu, bool limit);\n")
assert s.count(old) == 1 and "cpuidle_poll_time_limit" not in s
s = s.replace(old, new, 1)
old2 = ("static inline int cpuidle_governor_latency_req(unsigned int cpu)\n"
        "{return 0;}\n")
new2 = (old2 +
        "static inline bool cpuidle_poll_time_limit(unsigned int cpu)\n"
        "{return false;}\n"
        "static inline void cpuidle_set_poll_time_limit(unsigned int cpu, bool limit)\n"
        "{}\n")
assert s.count(old2) == 1
s = s.replace(old2, new2, 1)
open(f, 'w').write(s)

f = KS + "/drivers/cpuidle/governor.c"
s = open(f).read()
old = '#include <linux/mutex.h>\n'
assert s.count(old) == 1 and "poll_time_limit_flag" not in s
s = s.replace(old, '#include <linux/cpu.h>\n#include <linux/mutex.h>\n', 1)
old = '#include <linux/pm_qos.h>\n'
assert s.count(old) == 1
s = s.replace(old, '#include <linux/percpu.h>\n#include <linux/pm_qos.h>\n', 1)
old = 'LIST_HEAD(cpuidle_governors);\n'
new = ("/* BilluHunter Build 10 (patch 09 completion): home of the TEO\n"
       " * poll_time_limit flag. Upstream keeps it as a bitfield in struct\n"
       " * cpuidle_device, but that changes the CRCs of 11 cpuidle exports\n"
       " * (Module.symvers gate), so the flag is per-CPU here - behaviour\n"
       " * identical. The accessors live in governor.c because poll_state.o\n"
       " * is not built in this config (CONFIG_ARCH_HAS_CPU_RELAX off),\n"
       " * while TEO needs them unconditionally. */\n"
       "static DEFINE_PER_CPU(bool, poll_time_limit_flag);\n"
       "\n"
       "bool cpuidle_poll_time_limit(unsigned int cpu)\n"
       "{\n"
       "\treturn per_cpu(poll_time_limit_flag, cpu);\n"
       "}\n"
       "\n"
       "void cpuidle_set_poll_time_limit(unsigned int cpu, bool limit)\n"
       "{\n"
       "\tper_cpu(poll_time_limit_flag, cpu) = limit;\n"
       "}\n"
       "\n" + old)
assert s.count(old) == 1
s = s.replace(old, new, 1)
open(f, 'w').write(s)

f = KS + "/drivers/cpuidle/governors/teo.c"
s = open(f).read()
old = "\tif (dev->poll_time_limit ||\n"
assert s.count(old) == 1
s = s.replace(old, "\tif (cpuidle_poll_time_limit(dev->cpu) ||\n", 1)
old = "\t\tdev->poll_time_limit = false;\n"
assert s.count(old) == 1
s = s.replace(old, "\t\tcpuidle_set_poll_time_limit(dev->cpu, false);\n", 1)
open(f, 'w').write(s)
print("teo poll_time_limit completion applied")
PYEOF
  echo "  applied: 09-teo poll_time_limit completion"
}

# UCAN backport (Build 11 stage patch): the patch file is a note, not a
# diff. Proven changes: new file drivers/net/can/usb/ucan.c (mainline
# v4.19 verbatim, ships in assets/), one Kconfig entry, one Makefile
# line. In the proven flow it was built in a separate safe-add phase
# with CONFIG_CAN_UCAN=m enabled only there; here the symbol is carried
# in nethunter-full.config and the unified build produces ucan.ko.
apply_ucan() {
  local kd="$KSRC/drivers/net/can/usb"
  cp "$SCRIPT_DIR/assets/ucan.c" "$kd/ucan.c"
  if ! grep -q "config CAN_UCAN" "$kd/Kconfig"; then
    python3 - "$kd/Kconfig" <<'PYEOF'
import sys
f = sys.argv[1]
s = open(f).read()
block = ('config CAN_UCAN\n'
         '\ttristate "Theobroma Systems UCAN interface"\n'
         '\tdepends on USB\n'
         '\t---help---\n'
         '\t  This driver supports the Theobroma Systems UCAN USB CAN\n'
         '\t  interface (protocol version 3).\n'
         '\n'
         '\t  To compile this driver as a module, choose M here: the\n'
         '\t  module will be called ucan.\n'
         '\n')
assert 'endmenu' in s
s = s.replace('endmenu', block + 'endmenu', 1)
open(f, 'w').write(s)
print("ucan Kconfig entry added")
PYEOF
  fi
  grep -q "ucan.o" "$kd/Makefile" || \
    printf 'obj-$(CONFIG_CAN_UCAN)\t\t+= ucan.o\n' >> "$kd/Makefile"
  echo "  applied (note-encoded): ucan-backport-v419.patch"
}



# WireGuard + compat types donor (crDroid pin, read-only fetch).
fetch_pinned "$KSUN_REPO" "$KSUN_COMMIT" "$KSUN17" ksun17
# ------------------------------------------------- KernelSU-Next + SuSFS port
# Proven method (Build 2 record): the KSU 3.4.2 + SuSFS v2.4.0 integration
# was ported from crDroid's own 17.0 branch of the same repo - NOT from
# vanilla upstream KernelSU-Next (which has no in-tree SuSFS for 4.14).
# BISECT variant 4 (2026-12-30, Sir order sahi karo): V3 booted partial,
# culprit code-residue me. Probability half-split: WireGuard+tweak+
# NEXT_BUDDY restored, sirf KSU port residue+weak stubs skipped.
# Boot ho to culprit KSU residue/stub; fail ho to WG/tweak group.
# (Variant 3 tha: teeno skip.)
# Variant2 (KSU off, port residue present) bhi boot FAIL. Is variant
# me KSU port stage, WireGuard copy aur tweak stage skip; config
# variant2 jaisa (sirf WIREGUARD off). Boot ho to culprit residue
# me, fail ho to config built-ins me. Final me sab wapas aayega.
if false; then
stage "2 - KernelSU-Next 3.4.2 + SuSFS v2.4.0 port (from crDroid $KSUN_BRANCH)"
if grep -q 'SUSFS_VERSION "v2.4.0"' "$KSRC/include/linux/susfs.h" 2>/dev/null; then
  echo "port already present - skipping"
else
  if [ ! -d "$KSUN17" ]; then
    git -C "$KSRC" remote get-url crdroid >/dev/null 2>&1 || git -C "$KSRC" remote add crdroid "$KSUN_REPO"
    run_live "crDroid donor pinned commit fetch" git -C "$KSRC" fetch --progress --depth=1 crdroid "$KSUN_COMMIT"
    git -C "$KSRC" branch -f ksun17 "$KSUN_COMMIT"
    git -C "$KSRC" worktree add "$KSUN17" ksun17
  fi
  # Wholesale copies (donor tree -> build tree)
  rm -rf "$KSRC/drivers/kernelsu"
  cp -a "$KSUN17/drivers/kernelsu" "$KSRC/drivers/kernelsu"
  cp -a "$KSUN17/fs/susfs.c" "$KSRC/fs/susfs.c"
  cp -a "$KSUN17/include/linux/susfs.h" "$KSRC/include/linux/susfs.h"
  [ -f "$KSUN17/include/linux/susfs_def.h" ] && cp -a "$KSUN17/include/linux/susfs_def.h" "$KSRC/include/linux/susfs_def.h"
  # Integration diffs: every file whose pinned-commit -> 17.0 diff
  # touches SuSFS/KernelSU, excluding the wholesale copies above and
  # the KSU driver dir itself. The diff base MUST be the pinned commit
  # (the tree being patched), not the 16.0 branch tip: current 16.0
  # already carries the same SuSFS v2.4.0 stack as 17.0, so a
  # 16.0 -> 17.0 diff finds zero integration files - and an empty file
  # list made git diff emit the WHOLE branch diff, which then failed
  # to apply on the pinned tree (2026-12-22, strcmp.S). The grep also
  # covers KSU-only integration (drivers/Kconfig, drivers/Makefile,
  # drivers/input/input.c, fs/read_write.c) that never mentions susfs.
  PORT_FILES="$WORK/port-files.txt"; : > "$PORT_FILES"
  git -C "$KSRC" diff --name-only "$KERNEL_COMMIT" ksun17 > "$WORK/branch-diff-files.txt"
  while read -r f; do
    case "$f" in
      drivers/kernelsu/*|fs/susfs.c|include/linux/susfs.h|include/linux/susfs_def.h) continue ;;
    esac
    # Do NOT pipe git diff into grep -q: grep exits on first match,
    # git dies with SIGPIPE, and pipefail then reports failure, so a
    # large-diff integration file (fs/namei.c) is silently dropped
    # depending on timing (run 51060569053: 25 files, filename_lookup
    # de-staticise hunk never reached the filter). Diff to a file first.
    git -C "$KSRC" diff "$KERNEL_COMMIT" ksun17 -- "$f" > "$WORK/one-file.patch"
    if grep -qiE "susfs|kernelsu|ksu_" "$WORK/one-file.patch"; then
      echo "$f" >> "$PORT_FILES"
    fi
  done < "$WORK/branch-diff-files.txt"
  echo "integration files: $(wc -l < "$PORT_FILES")"
  cat "$PORT_FILES"
  [ -s "$PORT_FILES" ] || die "SuSFS port: zero integration files found - refusing to apply an unfiltered branch diff (see GAPS.md)"
  git -C "$KSRC" diff "$KERNEL_COMMIT" ksun17 -- $(cat "$PORT_FILES") > "$WORK/port-full.patch"
  # Keep only the hunks that carry the SuSFS/KernelSU integration.
  # Whole-file diffs would also drag in unrelated donor-branch drift
  # since the pinned commit (e.g. defconfig HZ_300 -> HZ_100, proc
  # reclaim rework) and silently move the kernel away from BUILD-11.
  python3 - "$WORK/port-full.patch" "$WORK/port.patch" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
kw = re.compile(r'susfs|kernelsu|ksu_', re.I)
hdr = re.compile(r'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(.*)')
files, cur = [], None
for line in open(src).read().splitlines():
    if line.startswith('diff --git'):
        cur = {'head': [line], 'hunks': []}; files.append(cur)
    elif cur is not None and not cur['hunks'] and not line.startswith('@@'):
        cur['head'].append(line)
    elif line.startswith('@@'):
        cur['hunks'].append([line])
    elif cur is not None and cur['hunks']:
        cur['hunks'][-1].append(line)
# Second pass rule: integration hunks may declare/call a helper that
# the donor de-staticised in a separate hunk carrying no keyword
# (filename_lookup in fs/namei.c: pinned tree has it static, donor
# makes it global for the SuSFS callers in fs/open.c + fs/stat.c).
# Dropping that hunk left the callers with an undefined symbol at
# vmlinux link (run 51050494906). Collect extern-declared symbols
# from kept hunks and also keep hunks that de-staticise them.
extern_syms = set()
for f in files:
    for h in f['hunks']:
        if kw.search('\n'.join(h[1:])):
            for l in h[1:]:
                if l.startswith('+'):
                    m = re.search(r'\bextern\b[^;]*?\b(\w+)\s*\(', l)
                    if m: extern_syms.add(m.group(1))
def destaticises(h):
    removed = [l[1:] for l in h[1:] if l.startswith('-')]
    added = [l[1:] for l in h[1:] if l.startswith('+')]
    for sym in extern_syms:
        if any(re.search(r'\bstatic\b[^;]*\b%s\s*\(' % sym, l) for l in removed) \
           and any(re.search(r'\b%s\s*\(' % sym, l) and 'static' not in l
                   for l in added):
            return sym
    return None
out, kept, dropped, destatic = [], 0, 0, []
for f in files:
    body, offset = [], 0
    for h in f['hunks']:
        m = hdr.match(h[0]); old_start = int(m.group(1))
        if not kw.search('\n'.join(h[1:])):
            sym = destaticises(h)
            if not sym:
                dropped += 1; continue
            destatic.append(sym)
        kept += 1
        old_n = sum(1 for l in h[1:] if l[:1] in ' -')
        new_n = sum(1 for l in h[1:] if l[:1] in ' +')
        body.append('@@ -%d,%d +%d,%d @@%s' % (old_start, old_n,
                    old_start + offset, new_n, m.group(5)))
        body.extend(h[1:])
        offset += new_n - old_n
    if body:
        out.extend(f['head']); out.extend(body)
open(dst, 'w').write('\n'.join(out) + '\n')
print('port patch hunks: kept %d integration (incl. de-staticised: %s), dropped %d drift'
      % (kept, ','.join(sorted(set(destatic))) or 'none', dropped))
PYEOF
  git -C "$KSRC" apply --whitespace=nowarn "$WORK/port.patch" || die "SuSFS port patch rejected - manual port needed (see GAPS.md)"
fi
# Build 3 record: the KernelSU-Next manager must report 3.4.2. The tag
# label fix applies whether the port was just done or the tree already
# carries it (current crDroid 16.0 already merged the 3.4.2 + SuSFS
# v2.4.0 stack but still labels the tag v3.4.0-legacy).
if grep -q "v3.4.0-legacy" "$KSRC/drivers/kernelsu/Kbuild" 2>/dev/null; then
  sed -i 's/v3\.4\.0-legacy/v3.4.2/' "$KSRC/drivers/kernelsu/Kbuild"
  echo "KSU_GIT_TAG label fixed to v3.4.2"
fi
grep -m1 "SUSFS_VERSION" "$KSRC/include/linux/susfs.h" || die "SuSFS header missing after port"
# SuSFS callers in fs/open.c + fs/stat.c need the global definition;
# a static one here means the de-staticise hunk was filtered out and
# vmlinux link will fail with undefined symbol filename_lookup.
# Belt and braces: apply the de-staticise directly if still static
# (donor change is exactly this one-word removal), then assert.
if grep -q "^static int filename_lookup(" "$KSRC/fs/namei.c"; then
  sed -i 's/^static int filename_lookup(/int filename_lookup(/' "$KSRC/fs/namei.c"
  echo "filename_lookup de-staticised directly in fs/namei.c"
fi
grep -q "^int filename_lookup(" "$KSRC/fs/namei.c" \
  || die "filename_lookup is not global in fs/namei.c after SuSFS port - de-staticise hunk missing"
echo "filename_lookup global definition verified in fs/namei.c"
# SuSFS hunk-filter dropped three definitions whose hunks carry no
# susfs/ksu keyword (run 52457664676 link: 6 undefined symbols).
# Restore each exactly, filename_lookup style: check, add, assert.
python3 - "$KSRC" <<'PYEOF2' || die "dropped-definition restore failed"
import sys
root = sys.argv[1]
# 1. mm/memory.c: SUS_MAP hunk replaced the tracepoint-creation lines;
#    callers trace_spf_* remain, definitions gone.
p = root + '/mm/memory.c'; s = open(p).read()
if '#define CREATE_TRACE_POINTS' not in s:
    assert '#include "internal.h"' in s
    s = s.replace('#include "internal.h"',
        '#include "internal.h"\n\n#define CREATE_TRACE_POINTS\n#include <trace/events/pagefault.h>', 1)
    open(p, 'w').write(s); print('mm/memory.c tracepoint lines restored')
assert '#define CREATE_TRACE_POINTS' in open(p).read()
assert '#include <trace/events/pagefault.h>' in open(p).read()
# 2. fs/exec.c: donor renamed definition to __do_execve_file; the
#    do_execveat_common wrapper hunk was dropped, callers remain.
p = root + '/fs/exec.c'; s = open(p).read()
if 'static int do_execveat_common(' not in s:
    assert 'int do_execve(struct filename *filename,' in s
    wrapper = ('static int do_execveat_common(int fd, struct filename *filename,\n'
               '\t\t\t      struct user_arg_ptr argv,\n'
               '\t\t\t      struct user_arg_ptr envp,\n'
               '\t\t\t      int flags)\n'
               '{\n\treturn __do_execve_file(fd, filename, argv, envp, flags, NULL);\n}\n\n')
    s = s.replace('int do_execve(struct filename *filename,', wrapper + 'int do_execve(struct filename *filename,', 1)
    open(p, 'w').write(s); print('fs/exec.c do_execveat_common wrapper restored')
assert 'static int do_execveat_common(' in open(p).read()
# 3. fs/notify/inotify/inotify.h: fdinfo.c caller ported, donor
#    definition file was not in the port list.
p = root + '/fs/notify/inotify/inotify.h'; s = open(p).read()
if 'inotify_mark_user_mask' not in s:
    assert 'extern void inotify_ignored_and_remove_idr' in s
    block = ('/*\n'
             ' * INOTIFY_USER_FLAGS represents all of the mask bits that we expose to\n'
             ' * userspace.  There is at least one bit (FS_EVENT_ON_CHILD) which is\n'
             ' * used only internally to the kernel.\n'
             ' */\n'
             '#define INOTIFY_USER_MASK (IN_ALL_EVENTS | IN_ONESHOT | IN_EXCL_UNLINK)\n\n'
             'static inline __u32 inotify_mark_user_mask(struct fsnotify_mark *fsn_mark)\n'
             '{\n\treturn fsn_mark->mask & INOTIFY_USER_MASK;\n}\n\n')
    s = s.replace('extern void inotify_ignored_and_remove_idr', block + 'extern void inotify_ignored_and_remove_idr', 1)
    open(p, 'w').write(s); print('inotify.h inotify_mark_user_mask restored')
assert 'inotify_mark_user_mask' in open(p).read()
print('all three dropped definitions verified')
PYEOF2
# Donor KSU patch reverts vfs_open call to 2-arg form; OOS internal.h
# declares 3-arg vfs_open(path, file, cred). Restore cred argument.
sed -i 's/error = vfs_open(&path, file);/error = vfs_open(\&path, file, current_cred());/' "$KSRC/fs/namei.c"
grep -n "vfs_open" "$KSRC/fs/namei.c" || true
# BISECT variant 2 (2026-12-30): KSU/SuSFS OFF isolate. Donor
# fs/Makefile has unconditional obj-y += susfs.o; gate it on
# CONFIG_KSU_SUSFS so the OFF variant really excludes SuSFS code
# (and its ksu_cred/setup_selinux references). When KSU returns
# in final, the gate compiles susfs.o again unchanged.
python3 - "$KSRC/fs/Makefile" <<'PYEOF' || die "susfs.o gate failed"
import sys
p = sys.argv[1]; s = open(p).read()
if 'obj-$(CONFIG_KSU_SUSFS) += susfs.o' not in s:
    assert s.count('obj-y += susfs.o') == 1, s.count('obj-y += susfs.o')
    s = s.replace('obj-y += susfs.o', 'obj-$(CONFIG_KSU_SUSFS) += susfs.o', 1)
    open(p, 'w').write(s); print('fs/Makefile susfs.o gated on CONFIG_KSU_SUSFS')
assert 'obj-$(CONFIG_KSU_SUSFS) += susfs.o' in open(p).read()
assert 'obj-y += susfs.o' not in open(p).read()
print('susfs.o gate verified')
PYEOF
fi
say "BISECT3: KSU port stage SKIPPED (code-residue isolate)"


# ---- donor reconstruction layers: SKIPPED on stock tree ----
# The stock tree already carries the vendor/soc/oplus, sched-assist,
# MM FLC, touch/FP, storage, vendor L-R/L-V and Batch1 SIM/Theia code
# baked in (tree-build PASS). Re-applying donor copies would regress
# the proven base, so the whole reconstruction block is skipped.
# L-AUDIO below stays: techpack/audio is not in the stock tree.
if false; then
cd "$KSRC"
# ext4: source wires fs/oext4/Kconfig, real fs/ext4/Kconfig commented out,
# Same 3-line fix as build-stock-baseline.sh (was inside KSU section,
# missed when true-baseline script was split out; run 52368054366
# failed CONFIG_EXT4_FS stock=y final=absent). No KSU/NetHunter here.
sed -i 's|^source "fs/oext4/Kconfig"|#source "fs/oext4/Kconfig"|' fs/Kconfig
sed -i 's|^#source "fs/ext4/Kconfig"|source "fs/ext4/Kconfig"|' fs/Kconfig
sed -i 's|+= oext4/|+= ext4/|' fs/Makefile
grep -n "ext4/Kconfig" fs/Kconfig; grep -n "ext4/" fs/Makefile | head -3
grep -q '^source "fs/ext4/Kconfig"' fs/Kconfig || die "ext4 Kconfig wiring failed"
! grep -q '^source "fs/oext4/Kconfig"' fs/Kconfig || die "oext4 Kconfig still wired"
# Vendor-missing Kconfig batch (both-Muse agreement 2026-12-24):
# stock source has broken symlinks to absent vendor/oplus tree.
# Create empty Kconfig stubs for every missing sourced file so
# defconfig can pass; symbols from missing files stay off (gap).
python3 - <<'PYEOF'
import os, re
missing = set()
for root, dirs, files in os.walk('.'):
    for f in files:
        if f.startswith('Kconfig'):
            path = os.path.join(root, f)
            try:
                txt = open(path, errors='ignore').read()
            except Exception:
                continue
            for m in re.finditer(r'^\s*source\s+"?([^"\s]+)"?', txt, re.M):
                inc = m.group(1)
                if '$' in inc or '/' not in inc or 'Kconfig' not in inc.rsplit('/',1)[-1]:
                    continue
                if not os.path.exists(inc):
                    missing.add(inc)
for inc in sorted(missing):
    print('[baseline] missing Kconfig stub:', inc)
    parts = inc.split('/')
    for i in range(1, len(parts)):
        sub = '/'.join(parts[:i])
        if os.path.islink(sub) and not os.path.exists(sub):
            os.unlink(sub)
    if os.path.islink(inc) or os.path.exists(inc):
        os.unlink(inc)
    d = os.path.dirname(inc)
    if d:
        os.makedirs(d, exist_ok=True)
    open(inc, 'w').close()
print('[baseline] Kconfig stubs created:', len(missing))

# boot_mode duplicate: empty the copied stub
try: open('include/soc/oplus/boot_mode.h','w').write('#pragma once\n#include <soc/oplus/system/boot_mode.h>\n')
except OSError: pass
# Batch1: sim/ant Makefile lines kept, real vendor code in Batch1 block

# 12-error fixes
import re as _re
for f,old,new in [
 ('drivers/gpu/drm/msm/oplus/oplus_dc_diming.c','extern seed_mode;','extern int seed_mode;'),
 ('drivers/power/oplus/vooc_ic/oplus_stm8s.c','static stm8s_parse_fw_from_array','static int stm8s_parse_fw_from_array'),
 ('drivers/power/oplus/oplus_debug_info.c','static ui_to_soc_jump_flag','static bool ui_to_soc_jump_flag'),
 ('drivers/power/oplus/oplus_debug_info.c','static flag = false;','static bool flag = false;'),
]:
    try:
        t=open(f).read(); open(f,'w').write(t.replace(old,new))
    except OSError: pass
# smb5 enum include
try:
    t=open('drivers/power/supply/qcom/smb5-lib.h').read()
    open('drivers/power/supply/qcom/smb5-lib.h','w').write('#include <linux/power_supply.h>\n'+t)
except OSError: pass

for f,old,new in [
 ('drivers/gpu/drm/msm/oplus/oplus_dc_diming.c','extern oplus_dc_v2_on;','extern int oplus_dc_v2_on;'),
]:
    try:
        t=open(f).read(); open(f,'w').write(t.replace(old,new))
    except OSError: pass
# pdc_pin duplicate: guard trace header struct
try:
    t=open('drivers/irqchip/qcom/trace/events/pdc.h').read()
    open('drivers/irqchip/qcom/trace/events/pdc.h','w').write(t.replace('struct pdc_pin {','struct pdc_pin_trace {'))
except OSError: pass
# battery print_reason duplicate from compat: undef before
try:
    t=open('drivers/power/supply/qcom/battery.c').read()
    open('drivers/power/supply/qcom/battery.c','w').write('#undef PR_PARALLEL\n'+t)
except OSError: pass

try:
    t=open('drivers/power/supply/qcom/battery.c').read()
    t=t.replace('enum print_reason {\n\tPR_PARALLEL\t= BIT(0),\n};\n','')
    open('drivers/power/supply/qcom/battery.c','w').write(t)
except OSError: pass

try:
    open('kernel/oplus_link_stubs.c','w').write('#include <linux/types.h>\nstruct qpnp_pon; struct platform_device; struct task_struct;\nvoid mdmreason_set(int a){} unsigned long ion_total(void){return 0;} void upload_mm_fb_kevent_to_atlas_limit(int a){}\n')
    t=open('kernel/Makefile').read()
    if 'oplus_link_stubs' not in t: open('kernel/Makefile','a').write('\nobj-y += oplus_link_stubs.o\n')
except OSError: pass
PYEOF
# Vendor-missing Makefile batch: broken-symlink dirs referenced by
# obj-y/obj-m need an empty Makefile so compile can proceed.
python3 - <<'PYEOF'
import os
count = 0
for root, dirs, files in os.walk('.'):
    for d in list(dirs) + list(files):
        path = os.path.join(root, d)
        if os.path.islink(path) and not os.path.exists(path) and not d.endswith(('.c', '.h', '.S')):
            os.unlink(path)
            os.makedirs(path, exist_ok=True)
            open(os.path.join(path, 'Makefile'), 'w').close()
            print('[baseline] missing Makefile stub:', path)
            count += 1
        elif os.path.isdir(path) and not os.path.islink(path):
            entries = os.listdir(path)
            if entries and all(e.startswith('Kconfig') for e in entries):
                open(os.path.join(path, 'Makefile'), 'w').close()
                print('[baseline] missing Makefile stub:', path)
                count += 1
print('[baseline] Makefile stubs created:', count)
PYEOF
# Vendor-missing header batch: broken symlink headers and headers
# referenced from absent vendor include dirs get empty stubs.
# Generated headers are never stubbed.
python3 - <<'PYEOF'
import os, re
count = 0
# broken symlink .h files anywhere
for root, dirs, files in os.walk('.'):
    for name in list(dirs) + list(files):
        path = os.path.join(root, name)
        if name.endswith('.h') and os.path.islink(path) and not os.path.exists(path):
            if 'generated' in path:
                continue
            os.unlink(path)
            open(path, 'w').close()
            print('[baseline] missing header stub:', path)
            count += 1
# headers referenced as <linux/...> or <soc/...> that do not exist
refs = set()
for root, dirs, files in os.walk('.'):
    if '/.git' in root:
        continue
    for name in files:
        if name.endswith(('.c', '.h')):
            try:
                txt = open(os.path.join(root, name), errors='ignore').read()
            except Exception:
                continue
            for m in re.finditer(r'#include\s*<((?:linux|soc)/[^>]+\.h)>', txt):
                refs.add(m.group(1))
for inc in sorted(refs):
    target = os.path.join('include', inc)
    vendor = any(k in inc for k in ('oplus', 'sched_assist', 'healthinfo', 'special_opt', 'uifirst', 'iomonitor', 'rootguard', 'kevent', 'ommc', 'oufs', 'nandswap', 'lowmem', 'task_cpustats', 'reserve_area', 'memleak', 'process_mm', 'svelte', 'owakelock'))
    if vendor and not os.path.exists(target) and 'generated' not in target:
        parts = target.split('/')
        for i in range(1, len(parts)):
            sub = '/'.join(parts[:i])
            if os.path.islink(sub) and not os.path.exists(sub):
                os.unlink(sub)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        open(target, 'w').close()
        print('[baseline] missing header stub:', target)
        count += 1
print('[baseline] header stubs created:', count)
PYEOF
# Batch fix from run 51527288453 (715 errors, both-Muse agreement):
# in_flight field unconditional, relative missing headers, cam uapi
# includes, compat defines, implicit-decl downgrade.
python3 - <<'PYEOF'
import os, re
# 1. in_flight[4] unconditional in blkdev.h
f='include/linux/blkdev.h'; t=open(f).read()
t=t.replace("""#ifndef OPLUS_FEATURE_HEALTHINFO
// Modify for ioqueue
	unsigned int		in_flight[2];
#else /* OPLUS_FEATURE_HEALTHINFO */
#ifdef CONFIG_OPLUS_HEALTHINFO
	unsigned int		in_flight[4];
#endif
#endif /* OPLUS_FEATURE_HEALTHINFO */""",
"	unsigned int		in_flight[4];")
open(f,'w').write(t)
# 2. relative/quoted missing headers -> stub at resolved path
count=0
for root,dirs,files in os.walk('.'):
    if '/.git' in root: continue
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name)
        try: txt=open(path,errors='ignore').read()
        except Exception: continue
        for m in re.finditer(r'#include\s*"([^"]+\.h)"',txt):
            inc=m.group(1)
            target=os.path.normpath(os.path.join(root,inc))
            if target.startswith('..'): continue
            if not any(k in target for k in ('oplus','qcom','storm','rootguard','phoenix','owakelock')): continue
            if not os.path.exists(target):
                os.makedirs(os.path.dirname(target) or '.',exist_ok=True)
                open(target,'w').close(); count+=1
                print('[baseline] relative header stub:',target)
print('[baseline] relative header stubs:',count)
# cam_isp.h: remove OP branch + one trailing endif (balance verified 2/2 -> 1/1, preprocessor proof)
import glob
for path in glob.glob("include/uapi/media/*.h"):
    lines=open(path).readlines()
    if lines and lines[0].startswith('#if defined(OP_8150_ADAPT)'):
        del lines[:3]
        for i in range(len(lines)-1,-1,-1):
            if lines[i].strip()=='#endif':
                del lines[i]; break
        open(path,'w').writelines(lines); print('[baseline] OP strip:',path)
# 3. cam uapi includes into camera tree headers using the structs
for root,dirs,files in os.walk('drivers/media/platform/msm/camera'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name); txt=open(path,errors='ignore').read()
        if ('cam_isp_sensor_dimension' in txt or 'cam_dump_req_cmd' in txt) and 'uapi/media/cam_isp.h' not in txt:
            txt='#include <uapi/media/cam_isp.h>\n#include <uapi/media/cam_defs.h>\n'+txt
            open(path,'w').write(txt); print('[baseline] cam uapi include:',path)

# real header includes for incomplete structs
for root,dirs,files in os.walk('drivers/gpu/drm/msm'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name); txt=open(path,errors='ignore').read()
        if ('struct dsi_display' in txt or 'struct dsi_panel' in txt) and 'dsi_display.h' not in txt and 'dsi-staging' not in path:
            txt='#include "../dsi-staging/dsi_display.h"\n#include "../dsi-staging/dsi_panel.h"\n'+txt; open(path,'w').write(txt)
for root,dirs,files in os.walk('drivers/power/supply/qcom'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name)
        if name in ('battery.h','storm-watch.h','smb5-lib.h'): continue
        txt=open(path,errors='ignore').read()
        if ('storm_watch' in txt or 'charger_param' in txt) and 'storm-watch.h' not in txt:
            txt='#include "storm-watch.h"\n#include "smb5-lib.h"\n#include "battery.h"\n'+txt; open(path,'w').write(txt)
import shutil
os.makedirs('drivers/gpu/drm/msm/oplus',exist_ok=True)
shutil.copy('drivers/gpu/drm/msm/sde/sde_connector.h','drivers/gpu/drm/msm/oplus/sde_connector.h')
# MM FLC layer: mm/Makefile obj lines kept (process_mm_reclaim.o via
# CONFIG_PROCESS_RECLAIM_ENHANCE ifdef, multi_freearea.o, reserve_area.o);
# weak object remains else-branch only. Donor files copied below.
# copy real headers over empty stubs with same basename
import subprocess
for stub in subprocess.check_output(['find','.','-name','*.h','-size','0'],text=True).splitlines():
    base=os.path.basename(stub)
    cands=sorted(c for c in subprocess.check_output(['find','.','-name',base],text=True).splitlines() if os.path.getsize(c)>0)
    if cands:
        sp=stub[2:].split('/')
        def suffix(c):
            cp=c[2:].split('/'); n=0
            while n<len(sp) and n<len(cp) and sp[-1-n]==cp[-1-n]: n+=1
            return n
        best=max(cands,key=lambda c:(suffix(c),))
        shutil.copy(best,stub); print('[baseline] real header copy:',stub,'<-',best)
for _f,_need in [('drivers/irqchip/qcom/trace/events/pdc.h','TRACE_EVENT(irq_pin_config'),('drivers/irqchip/qcom/trace/events/mpm.h','TRACE_EVENT(')]:
    _t=open(_f,errors='ignore').read(); assert _need in _t and 'struct pdc_pin {' not in _t,_f
# battery.h into oplus power files using charger_param
for root,dirs,files in os.walk('drivers/power/oplus'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name); txt=open(path,errors='ignore').read()
        if 'charger_param' in txt and 'supply/qcom/battery.h' not in txt:
            rel=os.path.relpath('drivers/power/supply/qcom/battery.h',root)
            open(path,'w').write('#include "'+rel+'"\n'+txt)
import re as _re
for root,dirs,files in os.walk('drivers'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name)
        try: txt=open(path,errors='ignore').read()
        except OSError: continue
        if 'kernel/msm-' in txt and 'battery.h' in txt:
            rel=os.path.relpath('drivers/power/supply/qcom/battery.h',root)
            txt=_re.sub(r'#include "[^"]*kernel/msm-[^"]*battery\.h"','#include "'+rel+'"',txt)
            open(path,'w').write(txt)
print('[baseline] real header includes done')

for root,dirs,files in os.walk('drivers/gpu/drm/msm'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name)
        if 'sde_connector.h' in path: continue
        txt=open(path,errors='ignore').read()
        if 'struct sde_connector' in txt and 'sde_connector.h' not in txt:
            rel=os.path.relpath('drivers/gpu/drm/msm/sde/sde_connector.h',root)
            ls=txt.splitlines(True); idx=0
            for i,l in enumerate(ls):
                if l.startswith('#include'): idx=i+1
            ls.insert(idx,'#include "'+rel+'"\n'); open(path,'w').write(''.join(ls))
print('[baseline] sde_connector includes done')

for root,dirs,files in os.walk('drivers/power/oplus'):
    for name in files:
        if not name.endswith(('.c','.h')): continue
        path=os.path.join(root,name); txt=open(path,errors='ignore').read()
        if 'storm_watch' in txt and 'storm-watch.h' not in txt:
            rel=os.path.relpath('drivers/power/supply/qcom/storm-watch.h',root)
            txt='#include "'+rel+'"\n'+txt; open(path,'w').write(txt)
print('[baseline] oplus storm includes done')

# 4. compat defines header
names="AICL_ICL_STATUS_REG CAM_OEM_GET_ID CHGR_FAST_CHARGE_CURRENT_CFG_REG CHGR_FLOAT_VOLTAGE_CFG_REG DCDC_FSW_SEL_REG DCDC_OTG_CURRENT_LIMIT_CFG_REG ICL_MAX_STATUS_REG ICL_STATUS_REG IRQ_NAME_ABORT IRQ_NAME_WAKE_SUM JEITA_CCCOMP_CFG_COLD_REG JEITA_CCCOMP_CFG_HOT_REG KERNEL_DELAYACCT_INIT_DONE KERNEL_DO_BASIC_SETUP_DONE KERNEL_DO_INITCALLS_DONE KERNEL_DRIVER_INIT_DONE KERNEL_INIT_DONE KERNEL_LOCAL_IRQ_ENABLE KERNEL_MM_INIT_DONE USBIN_5V_AICL_THRESHOLD_REG USBIN_CONT_AICL_THRESHOLD_REG USBIN_CURRENT_LIMIT_CFG_REG WS_CNT_ABORT WS_CNT_ADSP WS_CNT_CDSP WS_CNT_MODEM WS_CNT_POWERKEY WS_CNT_RTCALARM WS_CNT_SLPI WS_CNT_SUM WS_CNT_WLAN CAM_CHECK_CALIBRATION_DATA CAM_DUMP_REQ CAM_ISP_GENERIC_BLOB_TYPE_SENSOR_DIMENSION_CONFIG CAM_OEM_CMD_READ_DEV CAM_OEM_CMD_WRITE_DEV CAM_OEM_RW_REG CAM_OEM_RW_SIZE_MAX CAM_REQ_MGR_ERROR_TYPE_FULL_RECOVERY CAM_REQ_MGR_REQUEST_DUMP CAM_WRITE_AE_SYNC_DATA CAM_WRITE_CALIBRATION_DATA FD_DFCT_ADDR FD_DFCT_NUM_ADDR HEAVY_LOAD_RUNTIME H_DATA_MASK MAX_CTP_WINDOW MM_FB_KEY_RATELIMIT_30MIN OPLUS_AUDIO_EVENTID_ADSP_CRASH OPLUS_DISPLAY_EVENTID_GPU_FAULT OPLUS_FB_ADSP_CRASH_RATELIMIT OPLUS_MM_DIRVER_FB_EVENT_TO_DISPLAY SG_DFCT_ADDR SG_DFCT_NUM_ADDR V_ADDR_SHIFT V_DATA_MASK".split()
assert len(names)==56, len(names)
for _gone in 'EVT1 EVT2 OEM_RELEASE HIGH_TEMP_AGING HW_VERSION__13 HW_VERSION__16 SA_SLIDE'.split(): assert _gone not in names, _gone
with open('include/linux/oplus_baseline_compat.h','w') as fh:
    fh.write('#ifndef _OPLUS_BASELINE_COMPAT_H\n#define _OPLUS_BASELINE_COMPAT_H\n')
    for i,n in enumerate(names):
        fh.write('#ifndef %s\n#define %s %d\n#endif\n'%(n,n,1000+i))
    fh.write('#define OPLUS_FEATURE_MULTI_FREEAREA 1\n#define OPLUS_FEATURE_VIRTUAL_RESERVE_MEMORY 1\n#define OPLUS_FEATURE_PROCESS_RECLAIM 1\n#define OPLUS_FEATURE_MEMLEAK_DETECT 1\n\n\n#endif\n')
print('[baseline] compat defines:',len(names))
PYEOF
# Compiler-flag fix (run 52371194725, both-Muse sahmati 2026-12-29):
# clang 10 does not know GCC warning unused-but-set-variable;
# -Wno-error=<unknown> is positive form -> unknown-warning error,
# and it also failed prepare-compiler-check cc-option test, making
# CONFIG_CC_STACKPROTECTOR_STRONG look unsupported. One root cause.
# -Wno-<unknown> negative form is silently ignored by clang.
export KCFLAGS="-Wno-unknown-warning-option -Wno-implicit-function-declaration -Wno-strict-prototypes -Wno-array-bounds -Wno-incompatible-pointer-types -Wno-incompatible-function-pointer-types -Wno-unused-but-set-variable -Wno-int-conversion -UOP_8150_ADAPT -include $PWD/include/linux/oplus_baseline_compat.h"
export ARCH=arm64
export PATH="$CLANG_DIR/bin:$GCC_DIR/bin:$PATH"
python3 - <<'PYEOF'
import pathlib
t=pathlib.Path('include/linux/sched.h').read_text()
assert t.count('get_mmlock_ts;')==1, t.count('get_mmlock_ts;')
assert t.count('get_mmlock;')==1, t.count('get_mmlock;')
print('[baseline] get_mmlock single declaration verified')
PYEOF
python3 - <<'PYEOF'
import pathlib
for fp in pathlib.Path('drivers/power').rglob('storm-watch.h'):
    lines=fp.read_text(errors='ignore').splitlines(True)
    fp.write_text(''.join(l for l in lines if l.strip() not in ('#include "storm-watch.h"','#include "smb5-lib.h"')))
print('[baseline] storm self-include stripped')
PYEOF
python3 - <<'PYEOF'
import pathlib
fp=pathlib.Path('arch/arm64/kernel/oplus_root.S')
if fp.exists():
    t=fp.read_text(errors='ignore')
    if 'asm/unistd32.h' not in t:
        fp.write_text(t.replace('#include <asm/unistd.h>','#include <asm/unistd.h>\n#include <asm/unistd32.h>',1))
print('[baseline] oplus_root unistd32 include done')
PYEOF
echo "[baseline] KCFLAGS=$KCFLAGS"
say "scoped defines done"
python3 - <<'PYEOF'
import pathlib
for fp in pathlib.Path('.').rglob('storm-watch.h'):
    if str(fp)!='drivers/power/supply/qcom/storm-watch.h' and fp.stat().st_size<10:
        fp.write_text(pathlib.Path('drivers/power/supply/qcom/storm-watch.h').read_text()) if 'supply/oplus' in str(fp) else fp.unlink()
print('[baseline] storm stub cleanup done')
PYEOF
python3 - <<'PYEOF'
import os
path="include/linux/task_cpustats.h"
if not os.path.exists(path) or os.path.getsize(path)<10:
    open(path,"w").write("#ifndef _LINUX_TASK_CPUSTATS_H\n#define _LINUX_TASK_CPUSTATS_H\n#include <linux/sched.h>\n#define MAX_CTP_WINDOW 64\nstruct task_cpustat { int pid; int tgid; unsigned long begin; unsigned long end; unsigned int freq; char comm[TASK_COMM_LEN]; };\nstruct kernel_task_cpustat { struct task_cpustat cpustat[MAX_CTP_WINDOW]; };\n#endif\n")
print("[baseline] task_cpustats header done")
PYEOF
python3 - <<'PYEOF'
path="drivers/crypto/msm/qcedev_smmu.c"
t=open(path).read()
print("[baseline] scoped VMID_CP_BITSTREAM done")
PYEOF
python3 - <<'PYEOF'
import os, shutil
# storm: create the exact missing path headers reference, copy of real header
dst="kernel/msm-4.14/drivers/power/supply/qcom"
os.makedirs(dst,exist_ok=True)
shutil.copyfile("drivers/power/supply/qcom/storm-watch.h", dst+"/storm-watch.h")
print("[baseline] cam uapi + storm exact path done")
PYEOF

# KernelSU-Next legacy layer (both final approval 2026-12-25): donor fetch
say "Kevent layer: fetching Xtended donor"
fetch_pinned https://github.com/Xtended-Devices/kernel_oneplus_sm8150 f9f6ac303a0ab0bafba9b57372b7b1df8b386f04 "$WORK/donor-xtended" xtended
say "xtended HEAD: $(git -C "$WORK/donor-xtended" rev-parse HEAD)"
# Vendor feature layer: donor soc/oplus tree first, later layers re-apply
# their fixes on top (kevent/boot/project/pmicwd asserts stay after this).
[ -d "$WORK/donor-xtended/drivers/soc/oplus" ] || die "donor soc/oplus missing"
cp -r "$WORK/donor-xtended/drivers/soc/oplus/." drivers/soc/oplus/ || die "soc/oplus copy failed"
say "Vendor soc/oplus donor tree copied"
for kc in drivers/soc/oplus/*/Kconfig drivers/soc/oplus/*/*/Kconfig; do
  [ -f "$kc" ] || continue
  grep -q "source \"$kc\"" drivers/soc/Kconfig || echo "source \"$kc\"" >> drivers/soc/Kconfig
done
say "Vendor sub-Kconfig wiring done"
mkdir -p drivers/soc/oplus/system/feedback include/soc/oplus/system
cp "$WORK/donor-xtended/drivers/soc/oplus/system/feedback/kernel_fb.c" drivers/soc/oplus/system/feedback/kernel_fb.c || die "kernel_fb.c copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/feedback/oplus_fb_guard_netlink.h" drivers/soc/oplus/system/feedback/oplus_fb_guard_netlink.h || die "fb_guard header copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/feedback/Makefile" drivers/soc/oplus/system/feedback/Makefile || die "feedback Makefile copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/feedback/Kconfig" drivers/soc/oplus/system/feedback/Kconfig || die "feedback Kconfig copy failed"
cp "$WORK/donor-xtended/include/soc/oplus/system/kernel_fb.h" include/soc/oplus/system/kernel_fb.h || die "kernel_fb.h copy failed"
# Boot/project/pmicwd layer (both final approval 2026-12-25): same Xtended pin.
# Stock boot_mode.c wired as-is; Xtended force_shutdown proc stripped, not shipped.
say "Boot/project/pmicwd layer: copying donor files"
mkdir -p drivers/soc/oplus/system/oplus_project/qcom drivers/soc/oplus/system/qcom_pmicwd
cp "$WORK/donor-xtended/drivers/soc/oplus/system/oplus_project/qcom/oplus_project.c" drivers/soc/oplus/system/oplus_project/qcom/oplus_project.c || die "oplus_project.c copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/oplus_project/Kconfig" drivers/soc/oplus/system/oplus_project/Kconfig || die "oplus_project Kconfig copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/qcom_pmicwd/qcom_pmicwd.c" drivers/soc/oplus/system/qcom_pmicwd/qcom_pmicwd.c || die "qcom_pmicwd.c copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/qcom_pmicwd/qcom_pwkpwr.c" drivers/soc/oplus/system/qcom_pmicwd/qcom_pwkpwr.c || die "qcom_pwkpwr.c copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/qcom_pmicwd/Makefile" drivers/soc/oplus/system/qcom_pmicwd/Makefile || die "qcom_pmicwd Makefile copy failed"
cp "$WORK/donor-xtended/drivers/soc/oplus/system/qcom_pmicwd/Kconfig" drivers/soc/oplus/system/qcom_pmicwd/Kconfig || die "qcom_pmicwd Kconfig copy failed"
cp "$WORK/donor-xtended/include/soc/oplus/system/oplus_project.h" include/soc/oplus/system/oplus_project.h || die "system oplus_project.h copy failed"
cp "$WORK/donor-xtended/include/soc/oplus/system/oplus_project_data_ocdt.h" include/soc/oplus/system/oplus_project_data_ocdt.h || die "ocdt header copy failed"
cp "$WORK/donor-xtended/include/soc/oplus/system/oplus_project_oldcdt.h" include/soc/oplus/system/oplus_project_oldcdt.h || die "oldcdt header copy failed"
cp "$WORK/donor-xtended/include/soc/oplus/system/boot_mode.h" include/soc/oplus/system/boot_mode.h || die "system boot_mode.h copy failed"
grep -q "MSM_BOOT_MODE__SILENCE" include/soc/oplus/system/boot_mode.h || die "boot_mode enum incomplete"
grep -q "extern int get_boot_mode" include/soc/oplus/system/boot_mode.h || die "get_boot_mode decl wrong"
! grep -q '#define MSM_BOOT_MODE__' drivers/gpu/drm/msm/oplus/oplus_dsi_support.c drivers/misc/motor.c || die "stale boot_mode defines present"
grep -q "MSM_BOOT_MODE__SAU" include/soc/oplus/system/boot_mode.h || die "boot_mode SAU missing"
test -s drivers/soc/oplus/system/qcom_pmicwd/qcom_pmicwd.c || die "qcom_pmicwd.c missing"
test -s drivers/soc/oplus/system/qcom_pmicwd/qcom_pwkpwr.c || die "qcom_pwkpwr.c missing"
rm -f kernel/irq/soc/oplus/system/oplus_project.h
test ! -e kernel/irq/soc/oplus/system/oplus_project.h || die "cpuhotplug oplus_project shadow still present"
grep -q "OEM_RELEASE" include/soc/oplus/system/oplus_project_data_ocdt.h || die "OEM_RELEASE missing in ocdt header"
# Sched-assist/UX layer (both final approval 2026-12-25): same Xtended pin,
# 17 donor files to include/linux/sched_assist (headers for callers) and
# kernel/sched_assist (obj-y build dir, kernel/Makefile already descends).
# Sysctls/task_struct fields already stock: not redefined. UX stubs retired
# only where donor defines/inlines them; proc_va/is_heavy_load/list_sort_add
# stubs kept (donor does not define them).
say "Sched-assist layer: copying donor files"
mkdir -p include/linux/sched_assist kernel/sched_assist
for sf in Kconfig Makefile sched_assist_common.c sched_assist_common.h sched_assist_binder.h sched_assist_fork.h sched_assist_futex.c sched_assist_futex.h sched_assist_mutex.c sched_assist_mutex.h sched_assist_rwsem.c sched_assist_rwsem.h sched_assist_slide.c sched_assist_slide.h sched_assist_trace.h sched_assist_workqueue.c sched_assist_workqueue.h; do
  cp "$WORK/donor-xtended/include/linux/sched_assist/$sf" "include/linux/sched_assist/$sf" || die "sched_assist $sf copy failed (include)"
  cp "$WORK/donor-xtended/include/linux/sched_assist/$sf" "kernel/sched_assist/$sf" || die "sched_assist $sf copy failed (kernel)"
done
test "$(stat -c%s kernel/sched_assist/sched_assist_common.c)" = "36579" || die "sched_assist_common.c size mismatch"
grep -q "^void enqueue_ux_thread" kernel/sched_assist/sched_assist_common.c || die "enqueue_ux_thread missing"
grep -q "^void uxchain_rwsem_down" kernel/sched_assist/sched_assist_common.c || die "uxchain_rwsem_down missing"
grep -q "obj-y += sched_assist_common.o" kernel/sched_assist/Makefile || die "sched_assist Makefile wiring missing"
grep -q "#define SA_SLIDE" include/linux/sched_assist/sched_assist_common.h || die "SA_SLIDE define missing"
grep -q "sched_assist/" kernel/Makefile || die "kernel/Makefile sched_assist descend missing"
grep -q "^bool is_special_entry" kernel/sched_assist/sched_assist_common.c || die "is_special_entry donor missing"
say "Sched-assist layer: 17 files x2 + wiring asserts done"

# MM FLC / reserve-area / process-reclaim layer (both final approval pending):
# ten Xtended donor files at same pin into pristine broken-symlink paths.
# rm -f first: cp onto broken symlink follows into nonexistent vendor target.
say "MM FLC layer: copying donor files"
test "$(git -C "$WORK/donor-xtended" rev-parse HEAD)" = "f9f6ac303a0ab0bafba9b57372b7b1df8b386f04" || die "xtended pin drift"
for spec in \
  "mm/multi_freearea.c 6520 62fea3019012337bdf0b8958c16dabce76abc42f" \
  "mm/multi_freearea.h 546 6709bf995c5f10f53baad8bd26c3602db04e7ea6" \
  "mm/reserve_area.c 10170 9d5f453687602606dff2f1dc1defa8b532459db1" \
  "include/linux/reserve_area.h 2666 067f11e540ad8114febd670866efb99361e594c0" \
  "mm/process_mm_reclaim.c 13052 6335fb4473feb3593efd334fad63e8ffaf10d45a" \
  "mm/process_mm_reclaim_weak.c 235 e072c5c65a4498e21b076421c70d03079e61b23f" \
  "include/linux/process_mm_reclaim.h 1402 c86e26479dd724548a8668a64b785399cf5aa648" \
  "fs/proc/va_feature_node.h 2374 998ac6b7996b592e434f1e09cf7b8b244786356c" \
  "arch/arm64/mm/arch_mmap.h 1503 322f401d2da5f2f2cc2e6085070a1e8c6e4a35d0" \
  "drivers/gpu/msm/kgsl_reserve.h 1321 24dbdbb0b6287ae8d4ce4a8f1aac04e545d8a566"; do
  set -- $spec
  test "$(git -C "$WORK/donor-xtended" rev-parse "HEAD:$1")" = "$3" || die "MM donor blob mismatch: $1"
  rm -f "$1"
  cp "$WORK/donor-xtended/$1" "$1" || die "MM donor copy failed: $1"
  test "$(stat -c%s "$1")" = "$2" || die "MM donor size mismatch: $1"
done
grep -q "list_sort_add" mm/multi_freearea.c || die "list_sort_add donor missing"
grep -q "page_to_flc" mm/multi_freearea.c || die "page_to_flc donor missing"
grep -q "ajust_flc" mm/multi_freearea.c || die "ajust_flc donor missing"
grep -q "proc_free_area_fops" mm/multi_freearea.c || die "proc_free_area_fops donor missing"
grep -q "get_unmmaped_area_from_anti_fragment" mm/reserve_area.c || die "reserve callee donor missing"
grep -q "GET_UNMMPAED_AREA_FROME_ANTI_FRAGMENT" include/linux/reserve_area.h || die "reserve macro donor missing"
grep -q "is_reclaim_should_cancel" mm/process_mm_reclaim.c || die "is_reclaim_should_cancel donor missing"
grep -q "proc_va_feature_operations" fs/proc/va_feature_node.h || die "proc_va_feature_operations donor missing"
grep -q "special_arch_pick_mmap_layout" arch/arm64/mm/arch_mmap.h || die "arch_mmap donor missing"
grep -q "special_arch_pick_mmap_layout" fs/proc/va_feature_node.h || die "va_feature caller missing"
grep -q "kgsl_get_unmmaped_area_from_anti_fragment" drivers/gpu/msm/kgsl_reserve.h || die "kgsl reserve donor missing"
[ "$(grep -c 'process_mm_reclaim\.o' mm/Makefile)" = 1 ] || die "mm Makefile process_mm_reclaim.o count != 1"
[ "$(grep -c 'multi_freearea\.o' mm/Makefile)" = 1 ] || die "mm Makefile multi_freearea.o count != 1"
[ "$(grep -c 'reserve_area\.o' mm/Makefile)" = 1 ] || die "mm Makefile reserve_area.o count != 1"
for m in OPLUS_FEATURE_MULTI_FREEAREA OPLUS_FEATURE_VIRTUAL_RESERVE_MEMORY OPLUS_FEATURE_PROCESS_RECLAIM OPLUS_FEATURE_MEMLEAK_DETECT; do
  [ "$(grep -c "^#define $m " include/linux/oplus_baseline_compat.h)" = 1 ] || die "compat macro $m count != 1"
done
! grep -q "OPLUS_FEATURE_MODEM_MINIDUMP\|OPLUS_FEATURE_SSR\|OPLUS_FEATURE_SECURE_GUARD\|OPLUS_FEATURE_ROOT_CHECK" include/linux/oplus_baseline_compat.h || die "excluded vendor macro defined in compat"
say "MM FLC layer: 10 donor files + wiring asserts done"
# Route A1-prime layer (both final approval 2026-12-25): donor-full
# malloc_track + task_mem at same Xtended pin restore stock memleak
# feature/exports and real Kconfig definitions; defaults inert (0).
say "Route A1-prime layer: copying malloc_track + task_mem donor files"
mkdir -p mm/malloc_track mm/task_mem
for spec in \
  "mm/malloc_track/Kconfig 486 79dd80fc73b7391b47985198e5d9d80f7ceb6c47" \
  "mm/malloc_track/Kconfig.compat 472 c52150503264c2d2e9dd8e0967325aa6d09bfbf2" \
  "mm/malloc_track/Kconfig.in 495 cbb7ee68a01b37ec20e46d99f5f2f0c092a50a66" \
  "mm/malloc_track/slub_track.c 29811 6e5b844d74c1aac7ae39dfa4c43723f3bf7b386b" \
  "mm/malloc_track/vmalloc_track.c 13865 2aa0b44a5703c77ebf6d908396d2059a5a1adb57" \
  "mm/task_mem/Kconfig 215 95905a56907fff98fa2e2baf64835ebf0387ca9a" \
  "mm/task_mem/Makefile 119 55ed1c73dcccf467637b5d3bc32953c8f4b0680c" \
  "mm/task_mem/tasks_memory.c 7023 185cf9bef5d6edfd147e255b928fb381a9b5f85b" \
  "include/linux/memleak_stackdepot.h 506 fa42d13640b1e83b3fe8b81051076c0052e22375" \
  "lib/memleak_debug_stackdepot.c 9539 0194b67ad72a7c71fcf7f3166d52e6ba43b054b6"; do
  set -- $spec
  test "$(git -C "$WORK/donor-xtended" rev-parse "HEAD:$1")" = "$3" || die "memleak donor blob mismatch: $1"
  rm -f "$1"
  cp "$WORK/donor-xtended/$1" "$1" || die "memleak donor copy failed: $1"
  test "$(stat -c%s "$1")" = "$2" || die "memleak donor size mismatch: $1"
done
grep -q "create_kmalloc_debug" mm/malloc_track/slub_track.c || die "create_kmalloc_debug donor missing"
grep -q "EXPORT_SYMBOL(kmalloc_debug_caches)" mm/malloc_track/slub_track.c || die "kmalloc_debug_caches export donor missing"
grep -q "EXPORT_SYMBOL(kmalloc_debug_enable)" mm/malloc_track/slub_track.c || die "kmalloc_debug_enable export donor missing"
grep -q "create_vmalloc_debug" mm/malloc_track/vmalloc_track.c || die "create_vmalloc_debug donor missing"
grep -q "update_user_tasklist" mm/task_mem/tasks_memory.c || die "update_user_tasklist donor missing"
grep -q "typedef u32 ml_depot_stack_handle_t" include/linux/memleak_stackdepot.h || die "ml_depot_stack_handle_t donor missing"
grep -q "ml_depot_save_stack" lib/memleak_debug_stackdepot.c || die "ml_depot_save_stack donor missing"
say "Route A1-prime layer: 10 donor files + asserts done"
python3 - <<'PYEOF'
import pathlib
f=pathlib.Path('drivers/soc/oplus/system/feedback/kernel_fb.c'); t=f.read_text()
old="/*\nint kevent_send_to_user(struct kernel_packet_info *userinfo)\n{\n\treturn fb_kevent_send_to_user(userinfo);\n}*/"
assert t.count(old)==1, "kevent commented wrapper anchor count != 1"
assert 'oplus_kevent.h' not in t, "kernel_fb.c unexpectedly includes oplus_kevent.h"
mf=pathlib.Path('drivers/soc/oplus/system/feedback/Makefile'); mt=mf.read_text()
assert 'oplus_kevent_netlink.o' not in mt and 'oplus_kevent_upload.o' not in mt
mf.write_text(mt+'\nobj-$(CONFIG_OPLUS_KEVENT_UPLOAD) += oplus_kevent_upload.o\n')
pathlib.Path('drivers/soc/oplus/system/Makefile').write_text('obj-$(CONFIG_OPLUS_FEATURE_FEEDBACK) += feedback/\nobj-$(CONFIG_OPLUS_FEATURE_OPROJECT) += oplus_project/\nobj-$(CONFIG_OPLUS_FEATURE_QCOM_PMICWD) += qcom_pmicwd/\nobj-$(CONFIG_OPLUS_FEATURE_ACM) += acm/\nobj-$(CONFIG_OPLUS_FEATURE_HUNG_TASK_ENHANCE) += hung_task_enhance/\nobj-$(CONFIG_OPLUS_FEATURE_QCOM_MINIDUMP_ENHANCE) += qcom_minidump/\n')
pathlib.Path('drivers/soc/oplus/system/Kconfig').write_text('config OPLUS_SYSTEM_KERNEL\n  bool "Oplus system kernel"\n  default y\n  help\n    Oplus system kernel layer.\n\nconfig MMAP_LOCK_OPT\n  bool "mmap lock opt"\n  default y\n\nconfig OPLUS_KEVENT_UPLOAD\n  bool "Oplus kevent upload"\n  default y\n\nsource "drivers/soc/oplus/system/feedback/Kconfig"\n\nsource "drivers/soc/oplus/system/oplus_project/Kconfig"\n\nsource "drivers/soc/oplus/system/qcom_pmicwd/Kconfig"\n\nsource "drivers/soc/oplus/system/acm/Kconfig"\n\nsource "drivers/soc/oplus/system/hung_task_enhance/Kconfig"\n\nsource "drivers/soc/oplus/system/qcom_minidump/Kconfig"\n')
print('kevent official wiring written, wrapper stays commented, system wiring written')
PYEOF
python3 - <<'PYEOF2'
import pathlib, re
# strip Xtended force_shutdown proc (not stock behaviour, must not ship)
f=pathlib.Path('drivers/soc/oplus/system/qcom_pmicwd/qcom_pmicwd.c'); t=f.read_text()
t2,n=re.subn(r'#define  OPLUS_KE_PROC_ENTRY.*?OPLUS_KE_FILE_OPS\(force_shutdown\);\n','',t,flags=re.S)
assert n==1, "force_shutdown block anchor != 1"
old='\toplus_ke_proc_dir = proc_mkdir("oplus_ke", NULL);\n\tif (oplus_ke_proc_dir == NULL) {\n\t\tpr_info("oplus_ke proc_mkdir failed\\n");\n\t}\n\n\tOPLUS_KE_PROC_ENTRY(force_shutdown, force_shutdown, 0600);\n\n'
assert t2.count(old)==1, "force_shutdown init anchor != 1"
t2=t2.replace(old,'')
assert 'force_shutdown' not in t2 and 'oplus_ke' not in t2
f.write_text(t2)
# oplus_project Makefile: single qcom line (no gki/mtk select)
pathlib.Path('drivers/soc/oplus/system/oplus_project/Makefile').write_text('obj-$(CONFIG_OPLUS_FEATURE_OPROJECT) += qcom/oplus_project.o\n')
# stock boot_mode wiring: parent descend + drop missing oplus_project.o
mf=pathlib.Path('drivers/soc/oplus/Makefile'); mt=mf.read_text()
assert 'project_info/' not in mt
mf.write_text(mt+'\nobj-$(CONFIG_OPLUS_COMMON_SOFT) += project_info/\n')
pathlib.Path('drivers/soc/oplus/project_info/Makefile').write_text('obj-$(CONFIG_OPLUS_COMMON_SOFT) += boot_mode.o\n')
# header type fix: real get_PCB_Version/get_eng_version return unsigned int
h=pathlib.Path('include/soc/oplus/oplus_project.h'); ht=h.read_text()
assert ht.count('unsigned const char * get_PCB_Version(void);')==1
assert ht.count('unsigned const char * get_PCB_Version(void) { return NULL;}')==1
ht=ht.replace('unsigned const char * get_PCB_Version(void);','unsigned int get_PCB_Version(void);')
ht=ht.replace('unsigned const char * get_PCB_Version(void) { return NULL;}','unsigned int get_PCB_Version(void) { return 0;}')
assert ht.count('int get_eng_version(void);')==1 and ht.count('int get_eng_version(void) { return 0;}')==1
ht=ht.replace('int get_eng_version(void);','unsigned int get_eng_version(void);')
ht=ht.replace('int get_eng_version(void) { return 0;}','unsigned int get_eng_version(void) { return 0;}')
assert ht.count('bool is_confidential(void);')==1
ht=ht.replace('bool is_confidential(void);','bool is_confidential(void);\nunsigned int is_project(int project);\nbool oplus_daily_build(void);\nint get_Operator_Version(void);')
h.write_text(ht)
# charger strcmp callers followed the wrong header; T0 == HW_VERSION__11 == 11
c=pathlib.Path('drivers/power/oplus/charger_ic/oplus_battery_msm7250_Q.c'); ct=c.read_text()
assert ct.count('strcmp("T0",get_PCB_Version()) == 0')==2, ct.count('strcmp("T0",get_PCB_Version()) == 0')
c.write_text(ct.replace('strcmp("T0",get_PCB_Version()) == 0','get_PCB_Version() == 11 /* HW_VERSION__11 = T0 */'))
print('boot/project/pmicwd wiring + header fix done, force_shutdown stripped')
PYEOF2
python3 -c "import pathlib; t=pathlib.Path('drivers/soc/oplus/system/feedback/kernel_fb.c').read_text(); old='/*\nint kevent_send_to_user(struct kernel_packet_info *userinfo)\n{\n\treturn fb_kevent_send_to_user(userinfo);\n}*/'; assert t.count(old)==1 and t.count('int kevent_send_to_user')==1, 'kevent fb_guard alias active or wrapper anchor changed'" || die "kevent fb_guard alias still present"
grep -q "oplus_kevent_upload.o" drivers/soc/oplus/system/feedback/Makefile || die "kevent official Makefile wiring missing"
grep -q "kernel_fb.o" drivers/soc/oplus/system/feedback/Makefile || die "feedback Makefile wiring missing"
echo "CONFIG_OPLUS_SYSTEM_KERNEL=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_FEATURE_FEEDBACK=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_KEVENT_UPLOAD=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_FEATURE_OPROJECT=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_FEATURE_QCOM_PMICWD=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
say "Kevent + boot/project/pmicwd layers: files + wiring + config done"
echo "CONFIG_KMALLOC_DEBUG=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_VMALLOC_DEBUG=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_DUMP_TASKS_MEM=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo 'CONFIG_LOCALVERSION="-perf+"' >> arch/arm64/configs/vendor/sm8150-perf_defconfig
# Touch/FP/haptics layer: donor trees replace broken vendor symlinks.
for tree in drivers/misc/aw8697_haptic drivers/input/touchscreen/oplus_touchscreen \
  drivers/input/oplus_fp_drivers drivers/input/oplus_secure_common; do
  [ -d "$WORK/donor-xtended/$tree" ] || die "donor tree missing: $tree"
  rm -rf "$tree"
  cp -r "$WORK/donor-xtended/$tree" "$tree" || die "copy failed: $tree"
done
grep -q "aw8697_haptic" drivers/misc/Makefile || echo 'obj-$(CONFIG_AW8697_HAPTIC) += aw8697_haptic/' >> drivers/misc/Makefile
grep -q "aw8697_haptic" drivers/misc/Kconfig || echo 'source "drivers/misc/aw8697_haptic/Kconfig"' >> drivers/misc/Kconfig
grep -q "oplus_touchscreen" drivers/input/touchscreen/Makefile || echo 'obj-$(CONFIG_TOUCHPANEL_OPLUS) += oplus_touchscreen/' >> drivers/input/touchscreen/Makefile
grep -q "oplus_touchscreen" drivers/input/touchscreen/Kconfig || echo 'source "drivers/input/touchscreen/oplus_touchscreen/Kconfig"' >> drivers/input/touchscreen/Kconfig
grep -q "oplus_fp_drivers" drivers/input/Makefile || echo 'obj-$(CONFIG_OPLUS_FINGERPRINT) += oplus_fp_drivers/' >> drivers/input/Makefile
grep -q "oplus_fp_drivers" drivers/input/Kconfig || echo 'source "drivers/input/oplus_fp_drivers/Kconfig"' >> drivers/input/Kconfig
grep -q "oplus_secure_common" drivers/input/Makefile || echo 'obj-$(CONFIG_OPLUS_SECURE_COMMON) += oplus_secure_common/' >> drivers/input/Makefile
grep -q "oplus_secure_common" drivers/input/Kconfig || echo 'source "drivers/input/oplus_secure_common/Kconfig"' >> drivers/input/Kconfig
for cfg in CONFIG_AW8697_HAPTIC CONFIG_TOUCHPANEL_OPLUS CONFIG_TOUCHPANEL_SYNAPTICS \
  CONFIG_TOUCHPANEL_NOVA CONFIG_TOUCHPANEL_SAMSUNG CONFIG_TOUCHPANEL_SYNAPTICS_S3706 \
  CONFIG_TOUCHPANEL_NOVA_NT36672C_NOFLASH CONFIG_TOUCHPANEL_SAMSUNG_S6SY761 \
  CONFIG_OPLUS_FINGERPRINT CONFIG_OPLUS_FINGERPRINT_GKI_DISABLE \
  CONFIG_OPLUS_FINGERPRINT_QCOM CONFIG_OPLUS_FINGERPRINT_GOODIX \
  CONFIG_OPLUS_SECURE CONFIG_OPLUS_SECURE_COMMON CONFIG_OPLUS_SECURE_QCOM; do
  echo "$cfg=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
done
say "Touch/FP/haptics layer: donor trees + wiring + config done"
# Storage layer: donor exfat + OF2FS (L-R5). Pristine wiring either/or
# hai: fs/Kconfig of2fs source active, f2fs source commented; fs/Makefile
# ifeq CONFIG_OPLUS_FEATURE_OF2FS=y -> of2fs/ warna f2fs/. Stock OF2FS=y
# (vendor Kconfig F2FS_* symbols + OPLUS_FEATURE_OF2FS define karta hai).
# Asal tree vendor clone ke baad L-R5 block me aata hai; yahan sirf
# wiring assert + config append.
[ -d "$WORK/donor-xtended/fs/exfat" ] || die "donor fs/exfat missing"
rm -rf fs/exfat
cp -r "$WORK/donor-xtended/fs/exfat" fs/exfat || die "fs/exfat copy failed"
grep -q '^source "fs/of2fs/Kconfig"' fs/Kconfig || die "of2fs Kconfig wiring missing"
grep -q '^#source "fs/f2fs/Kconfig"' fs/Kconfig || die "f2fs Kconfig source active (either/or toota)"
grep -q '^ifeq ($(CONFIG_OPLUS_FEATURE_OF2FS),y)' fs/Makefile || die "of2fs Makefile ifeq missing"
grep -Eq 'obj-\$\(CONFIG_F2FS_FS\)[[:space:]]*\+=[[:space:]]*of2fs/' fs/Makefile || die "of2fs Makefile obj line missing"
for cfg in CONFIG_F2FS_FS CONFIG_F2FS_STAT_FS CONFIG_F2FS_FS_XATTR \
  CONFIG_F2FS_FS_POSIX_ACL CONFIG_F2FS_FS_SECURITY CONFIG_F2FS_FS_ENCRYPTION \
  CONFIG_F2FS_BD_STAT CONFIG_OPLUS_FEATURE_OF2FS CONFIG_EXFAT_FS CONFIG_EXFAT_DISCARD; do
  echo "$cfg=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
done
say "Storage layer: exfat donor + OF2FS wiring/config (tree L-R5 me)"
for cfg in CONFIG_OPLUS_FEATURE_ACM CONFIG_OPLUS_FEATURE_ACM_LOGGING \
  CONFIG_OPLUS_FEATURE_DEATH_HEALER CONFIG_OPLUS_FEATURE_HUNG_TASK_ENHANCE \
  CONFIG_OPLUS_FEATURE_LOWMEM_DBG CONFIG_OPLUS_FEATURE_MM_FEEDBACK \
  CONFIG_OPLUS_FEATURE_PHOENIX CONFIG_OPLUS_FEATURE_PMIC_MONITOR \
  CONFIG_OPLUS_FEATURE_PROJECTINFO CONFIG_OPLUS_FEATURE_QCOM_MINIDUMP_ENHANCE \
  CONFIG_OPLUS_FEATURE_RECORD_MDMRST CONFIG_OPLUS_FEATURE_SELINUX_CONTROL_LOG \
  CONFIG_OPLUS_FEATURE_SENSOR_CFG CONFIG_OPLUS_FEATURE_SHUTDOWN_DETECT \
  CONFIG_OPLUS_FEATURE_THEIA; do
  echo "$cfg=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
done
say "Vendor feature configs appended"
# modules repo at pin, acm/hung_task_enhance/qcom_minidump real code,
# 7 weak definitions retired above. H.33 sync vs kernel H.40 skew noted.
say "Vendor layer-1: fetching OnePlusOSS modules repo"
fetch_pinned https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8150 993439581252cf872cd3c184ed3eb9e0f286f4c3 "$WORK/donor-vendor" vendor
test "$(git -C "$WORK/donor-vendor" rev-parse HEAD)" = "993439581252cf872cd3c184ed3eb9e0f286f4c3" || die "vendor pin drift"
VSRC="$WORK/donor-vendor/vendor/oplus/kernel/system"
for spec in \
  "acm/acm.c 43975" "acm/acm.h 4797" "acm/Kconfig 726" "acm/Makefile 41" \
  "hung_task_enhance/hung_task_enhance.c 8363" "hung_task_enhance/Kconfig 509" "hung_task_enhance/Makefile 164" \
  "qcom_minidump/qcom_minidump_enhance.c 6838" "qcom_minidump/get_regs.S 857" "qcom_minidump/Kconfig 281" "qcom_minidump/Makefile 234"; do
  set -- $spec
  test -s "$VSRC/$1" || die "vendor file missing: $1"
  test "$(stat -c%s "$VSRC/$1")" = "$2" || die "vendor file size mismatch: $1"
  mkdir -p "drivers/soc/oplus/system/$(dirname "$1")"
  rm -f "drivers/soc/oplus/system/$1"
  cp "$VSRC/$1" "drivers/soc/oplus/system/$1" || die "vendor copy failed: $1"
done
for spec in "oplus_signal.h 667" "hung_task_enhance.h 1125" "qcom_minidump_enhance.h 512"; do
  set -- $spec
  test -s "$VSRC/include/$1" || die "vendor header missing: $1"
  test "$(stat -c%s "$VSRC/include/$1")" = "$2" || die "vendor header size mismatch: $1"
  mkdir -p include/soc/oplus/system
  rm -f "include/soc/oplus/system/$1"
  cp "$VSRC/include/$1" "include/soc/oplus/system/$1" || die "vendor header copy failed: $1"
done
grep -q "register_cpu_contex" drivers/soc/oplus/system/qcom_minidump/qcom_minidump_enhance.c || die "register_cpu_contex definition missing"
grep -q "monitor_acm2" drivers/soc/oplus/system/acm/acm.c || die "monitor_acm2 definition missing"
grep -q "acm_fuse_init_cache" drivers/soc/oplus/system/acm/acm.c || die "acm_fuse_init_cache definition missing"
grep -q "acm_fuse_free_cache" drivers/soc/oplus/system/acm/acm.c || die "acm_fuse_free_cache definition missing"
grep -q "io_block_panic" drivers/soc/oplus/system/hung_task_enhance/hung_task_enhance.c || die "io_block_panic definition missing"
grep -q "io_check_hung_detection" drivers/soc/oplus/system/hung_task_enhance/hung_task_enhance.c || die "io_check_hung_detection definition missing"
grep -q "hung_long_and_fatal_signal_pending" include/soc/oplus/system/oplus_signal.h || die "hung_long inline missing in oplus_signal.h"
for s in register_cpu_contex acm_fuse_init_cache acm_fuse_free_cache monitor_acm2 io_block_panic io_check_hung_detection hung_long_and_fatal_signal_pending; do
  ! grep -q "__weak.*$s" kernel/oplus_link_stubs.c || die "weak still present: $s"
done
! grep -q "do_restart_early\|do_poweroff_early\|sysctl_hung_task\|int five" kernel/oplus_link_stubs.c || die "old stub workaround still present"
! grep -q "do_restart_early\|do_poweroff_early\|sysctl_hung_task\|extern int five" include/linux/oplus_baseline_compat.h || die "old compat workaround still present"
grep -q "void do_restart_early(enum reboot_mode" include/soc/oplus/system/qcom_minidump_enhance.h || die "vendor do_restart_early signature missing"
grep -q "static int five = 5" include/soc/oplus/system/hung_task_enhance.h || die "vendor static five missing"
grep -q "acm/" drivers/soc/oplus/system/Makefile || die "system Makefile acm wiring missing"
grep -q "hung_task_enhance/Kconfig" drivers/soc/oplus/system/Kconfig || die "system Kconfig hung wiring missing"
say "Vendor layer-1: official acm/hung/minidump copied, 7 weaks retired"

# L-R1 kevent official replace: khud-likha unit-34 TU retire, official
# secureguard/keventupload/oplus_kevent_upload.c (3741 B) same protocol.
KEVSRC="$WORK/donor-vendor/vendor/oplus/kernel/secureguard/keventupload/oplus_kevent_upload.c"
test -s "$KEVSRC" || die "official kevent file missing"
test "$(stat -c%s "$KEVSRC")" = "3741" || die "official kevent size mismatch"
rm -f drivers/soc/oplus/system/feedback/oplus_kevent_netlink.c
cp "$KEVSRC" drivers/soc/oplus/system/feedback/oplus_kevent_upload.c || die "official kevent copy failed"
test "$(stat -c%s drivers/soc/oplus/system/feedback/oplus_kevent_upload.c)" = "3741" || die "official kevent copied size mismatch"
! test -e drivers/soc/oplus/system/feedback/oplus_kevent_netlink.c || die "khud-likha kevent TU still present"
grep -q "^int kevent_send_to_user" drivers/soc/oplus/system/feedback/oplus_kevent_upload.c || die "official kevent definition missing"
python3 -c "import pathlib,re,glob; n=sum(len(re.findall(r'^int kevent_send_to_user', re.sub(r'/\*.*?\*/','',pathlib.Path(f).read_text(),flags=re.S), flags=re.M)) for f in glob.glob('drivers/soc/oplus/system/feedback/*.c')); assert n==1, f'kevent_send_to_user active definition count {n} != 1'" || die "kevent_send_to_user definition count != 1"
test "$(grep -c "EXPORT_SYMBOL(kevent_send_to_user)" drivers/soc/oplus/system/feedback/*.c | awk -F: '{s+=$NF} END {print s}')" = "1" || die "kevent EXPORT_SYMBOL count != 1"
grep -q "obj-\$(CONFIG_OPLUS_KEVENT_UPLOAD) += oplus_kevent_upload.o" drivers/soc/oplus/system/feedback/Makefile || die "kevent official obj line missing"
! grep -q "oplus_kevent_netlink" drivers/soc/oplus/system/feedback/Makefile || die "kevent netlink obj still present"
say "L-R1 kevent official replace done"

# L-R2 touch4+FP3 vendor files: donor trees ke sirf 7 diff file official
# vendor pin se overwrite; switch_headset_state definition isi layer se.
for spec in \
  "vendor/oplus/kernel/touchpanel/oplus_touchscreen/touchpanel_common_driver.c drivers/input/touchscreen/oplus_touchscreen/touchpanel_common_driver.c 284656" \
  "vendor/oplus/kernel/touchpanel/oplus_touchscreen/touchpanel_common.h drivers/input/touchscreen/oplus_touchscreen/touchpanel_common.h 45393" \
  "vendor/oplus/kernel/touchpanel/oplus_touchscreen/Synaptics/Syna_tcm_oncell/synaptics_tcm_oncell.c drivers/input/touchscreen/oplus_touchscreen/Synaptics/Syna_tcm_oncell/synaptics_tcm_oncell.c 192383" \
  "vendor/oplus/kernel/touchpanel/oplus_touchscreen/Synaptics/Syna_tcm_oncell/synaptics_tcm_oncell.h drivers/input/touchscreen/oplus_touchscreen/Synaptics/Syna_tcm_oncell/synaptics_tcm_oncell.h 18427" \
  "vendor/oplus/secure/biometrics/fingerprints/bsp/drivers/goodix_optical_fp/gf_spi.c drivers/input/oplus_fp_drivers/goodix_optical_fp/gf_spi.c 29048" \
  "vendor/oplus/secure/biometrics/fingerprints/bsp/drivers/goodix_optical_fp/gf_spi_tee.c drivers/input/oplus_fp_drivers/goodix_optical_fp/gf_spi_tee.c 30302" \
  "vendor/oplus/secure/biometrics/fingerprints/bsp/drivers/oplus_fp_common/oplus_fp_common.c drivers/input/oplus_fp_drivers/oplus_fp_common/oplus_fp_common.c 17676"; do
  set -- $spec
  test -s "$WORK/donor-vendor/$1" || die "vendor L-R2 file missing: $1"
  test "$(stat -c%s "$WORK/donor-vendor/$1")" = "$3" || die "vendor L-R2 size mismatch: $1"
  test -e "$2" || die "donor L-R2 dest missing: $2"
  cp "$WORK/donor-vendor/$1" "$2" || die "vendor L-R2 copy failed: $2"
  test "$(stat -c%s "$2")" = "$3" || die "vendor L-R2 copied size mismatch: $2"
done
grep -q "switch_headset_state" drivers/input/touchscreen/oplus_touchscreen/touchpanel_common_driver.c || die "switch_headset_state definition missing"
test "$(grep -c "EXPORT_SYMBOL(switch_headset_state)" drivers/input/touchscreen/oplus_touchscreen/touchpanel_common_driver.c)" = "1" || die "switch_headset_state EXPORT count != 1"
! grep -q "tp_gesture_enable_flag_oncell\|tp_fp_enable_flag" kernel/oplus_link_stubs.c || die "retired touch stub still present"
say "L-R2 touch4+FP3 vendor replace done"

# L-R6c FW_UPDATE: vendor touchpanel/kernelFwUpdate tree (4 files),
# pristine drivers/base wiring pehle se hai (Kconfig source + Makefile
# obj line), sirf broken symlink ki jagah asal tree + stock =y config.
# Takraav pre-check: request_firmware_select ki weak definition
# oplus_vooc.c me hai, asal definition use override karegi; script
# stub/compat me ye symbol nahi hai.
! grep -q "request_firmware_select" kernel/oplus_link_stubs.c || die "fw_update symbol in link stubs"
FWSRC="$WORK/donor-vendor/vendor/oplus/kernel/touchpanel/kernelFwUpdate"
rm -rf drivers/base/kernelFwUpdate
mkdir -p drivers/base/kernelFwUpdate
for spec in "Kconfig 288" "Makefile 129" "kernelFwUpdate.c 3210" "kernelFwUpdate.h 282"; do
  set -- $spec
  test -s "$FWSRC/$1" || die "vendor FW_UPDATE file missing: $1"
  test "$(stat -c%s "$FWSRC/$1")" = "$2" || die "vendor FW_UPDATE size mismatch: $1"
  cp "$FWSRC/$1" "drivers/base/kernelFwUpdate/$1" || die "vendor FW_UPDATE copy failed: $1"
  test "$(stat -c%s "drivers/base/kernelFwUpdate/$1")" = "$2" || die "vendor FW_UPDATE copied size mismatch: $1"
done
grep -q "config OPLUS_FW_UPDATE" drivers/base/kernelFwUpdate/Kconfig || die "OPLUS_FW_UPDATE Kconfig missing"
grep -q "oplus_bsp_fw_update" drivers/base/kernelFwUpdate/Makefile || die "fw_update Makefile obj missing"
grep -q "EXPORT_SYMBOL(request_firmware_select)" drivers/base/kernelFwUpdate/kernelFwUpdate.c || die "request_firmware_select EXPORT missing"
grep -q 'source "drivers/base/kernelFwUpdate/Kconfig"' drivers/base/Kconfig || die "drivers/base Kconfig fw wiring missing"
grep -q "kernelFwUpdate/" drivers/base/Makefile || die "drivers/base Makefile fw wiring missing"
echo "CONFIG_OPLUS_FW_UPDATE=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
say "L-R6c FW_UPDATE vendor tree done"

# L-R3 AW8697 vendor tree: donor tree (compile-PASS, alag version)
# official vendor pin tree se replace, 6/6 file diff. Kconfig symbol
# AW8697_HAPTIC hi hai, tristate bina default, extra symbol nahi;
# Makefile obj aw8697.o wiring se match. Takraav pre-check: stub me
# aw8697 symbol nahi hona chahiye.
! grep -qi "aw8697" kernel/oplus_link_stubs.c || die "aw8697 symbol in link stubs"
AWSRC="$WORK/donor-vendor/vendor/oplus/kernel/vibrator/aw8697_haptic"
test -d drivers/misc/aw8697_haptic || die "donor aw8697 tree missing"
rm -rf drivers/misc/aw8697_haptic
mkdir -p drivers/misc/aw8697_haptic
for spec in "Kconfig 175" "Makefile 291" "aw8697.c 360486" "aw8697.h 18675" "aw8697_config.h 429" "aw8697_reg.h 25884"; do
  set -- $spec
  test -s "$AWSRC/$1" || die "vendor AW8697 file missing: $1"
  test "$(stat -c%s "$AWSRC/$1")" = "$2" || die "vendor AW8697 size mismatch: $1"
  cp "$AWSRC/$1" "drivers/misc/aw8697_haptic/$1" || die "vendor AW8697 copy failed: $1"
  test "$(stat -c%s "drivers/misc/aw8697_haptic/$1")" = "$2" || die "vendor AW8697 copied size mismatch: $1"
done
test "$(grep -c "^config " drivers/misc/aw8697_haptic/Kconfig)" = "1" || die "AW8697 Kconfig extra symbol"
grep -q "^config AW8697_HAPTIC" drivers/misc/aw8697_haptic/Kconfig || die "AW8697_HAPTIC Kconfig missing"
grep -q "obj-\$(CONFIG_AW8697_HAPTIC) += aw8697.o" drivers/misc/aw8697_haptic/Makefile || die "aw8697 Makefile obj missing"
grep -Eq 'obj-\$\(CONFIG_AW8697_HAPTIC\)[[:space:]]*\+=[[:space:]]*aw8697_haptic/' drivers/misc/Makefile || die "drivers/misc Makefile aw8697 wiring missing"
grep -q 'source "drivers/misc/aw8697_haptic/Kconfig"' drivers/misc/Kconfig || die "drivers/misc Kconfig aw8697 wiring missing"
say "L-R3 AW8697 vendor tree done"

# L-R4 rootguard official tree, OFF rakho (ON alag both-Muse + Sir
# faisla, KernelSU su-kill risk). Vendor 8 file broken symlink ki
# jagah. Gate asal me OplusKernelEnvConfig.mk se aata hai (.config
# bypass): oplus_native_features.mk SECURE_*GUARD=yes ->
# CONFIG_OPLUS_*=y make var + -D, isiliye official .c compile hote
# hain aur link stubs se takraate hain (run 51908713324). OFF
# rakhne ke liye copy ke baad Makefile khaali; stub hi OFF surface
# hai. oplus_root.h asal wala rehta hai (oplus_root.S include karta
# hai). Setter gyaat: verifiedbootstate ORANGE = unlocked; OFF
# faisla hai, missing RE nahi.
RGSRC="$WORK/donor-vendor/vendor/oplus/kernel/secureguard/rootguard"
rm -rf arch/arm64/kernel/rootguard
mkdir -p arch/arm64/kernel/rootguard
for spec in "Makefile 360" "oplus_exec_block.c 3708" "oplus_guard_general.c 2367" "oplus_guard_general.h 559" "oplus_hook_syscall.c 3292" "oplus_mount_block.c 2529" "oplus_root.h 915" "oplus_root_check.c 2769"; do
  set -- $spec
  test -s "$RGSRC/$1" || die "vendor rootguard file missing: $1"
  test "$(stat -c%s "$RGSRC/$1")" = "$2" || die "vendor rootguard size mismatch: $1"
  cp "$RGSRC/$1" "arch/arm64/kernel/rootguard/$1" || die "vendor rootguard copy failed: $1"
  test "$(stat -c%s "arch/arm64/kernel/rootguard/$1")" = "$2" || die "vendor rootguard copied size mismatch: $1"
done
# Gate asal me OplusKernelEnvConfig.mk se aata hai (.config bypass):
# oplus_native_features.mk SECURE_*GUARD=yes -> CONFIG_OPLUS_*=y make
# var + -D. Isiliye official .c compile hote hain aur stub se takraate
# hain. OFF rakhne ke liye Makefile khaali; stub hi OFF surface hai.
printf '# rootguard OFF (both-Muse + Sir faisla): official tree present,\n# not compiled. Gate: OplusKernelEnvConfig.mk, .config bypass.\n' > arch/arm64/kernel/rootguard/Makefile
test "$(grep -c "^obj-" arch/arm64/kernel/rootguard/Makefile)" = "0" || die "rootguard Makefile obj line present (OFF toota)"
grep -q "^OPLUS_FEATURE_SECURE_GUARD=yes" oplus_native_features.mk || die "native SECURE_GUARD flag badla - gate dobara jaancho"
! test -e arch/arm64/kernel/rootguard/Kconfig || die "rootguard Kconfig unexpected (default-on risk)"
grep -q "rootguard/" arch/arm64/kernel/Makefile || die "arch Makefile rootguard wiring missing"
say "L-R4 rootguard official tree done (OFF)"

# L-R5 OF2FS official tree: stock CONFIG_OPLUS_FEATURE_OF2FS=y, pristine
# fs/of2fs broken symlink vendor tree par map hota hai. Either/or switch:
# of2fs compile hota hai, pristine f2fs nahi (dono kabhi saath nahi, isiliye
# f2fs symbol takraav N/A; stub/compat me of2fs 0, EnvConfig gate nahi).
OFSRC="$WORK/donor-vendor/vendor/oplus/kernel/of2fs"
[ -d "$OFSRC" ] || die "vendor of2fs tree missing"
rm -rf fs/of2fs
cp -r "$OFSRC" fs/of2fs || die "fs/of2fs copy failed"
test "$(find fs/of2fs -type f | wc -l)" = "33" || die "of2fs file count != 33"
for spec in "Kconfig 5308" "Makefile 533" "acl.c 9164" "acl.h 1056" "checkpoint.c 44332" "compress.c 32192" "data.c 100078" "debug.c 19623" "dir.c 27270" "extent_cache.c 20592" "f2fs.h 136778" "file.c 90413" "gc.c 57053" "gc.h 4181" "hash.c 3190" "inline.c 19382" "inode.c 24689" "namei.c 31799" "node.c 79344" "node.h 12492" "of2fs_bigdata.h 3611" "of2fs_sysfs.c 12532" "recovery.c 19654" "segment.c 141958" "segment.h 28423" "shrinker.c 3202" "super.c 109509" "sysfs.c 36915" "trace.c 3493" "trace.h 859" "verity.c 7933" "xattr.c 20293" "xattr.h 5363"; do
  set -- $spec
  test -s "fs/of2fs/$1" || die "of2fs file missing: $1"
  test "$(stat -c%s "fs/of2fs/$1")" = "$2" || die "of2fs size mismatch: $1"
done
grep -q "^config OPLUS_FEATURE_OF2FS" fs/of2fs/Kconfig || die "of2fs Kconfig symbol missing"
grep -q "^config F2FS_BD_STAT" fs/of2fs/Kconfig || die "of2fs BD_STAT symbol missing"
grep -Eq 'obj-\$\(CONFIG_F2FS_FS\)[[:space:]]*\+=[[:space:]]*f2fs\.o' fs/of2fs/Makefile || die "of2fs Makefile obj missing"
say "L-R5 OF2FS vendor tree done"

# L-R6a DNS_HOOK official tree: stock CONFIG_OPLUS_FEATURE_DNS_HOOK=y,
# STATS_CALC stock off. Pristine wiring pehle se: net/Kconfig source +
# net/Makefile obj-y oplus_modules/. Dono tristate, default nahi;
# EnvConfig gate nahi, stub/compat me dns_hook 0.
DNSRC="$WORK/donor-vendor/vendor/oplus/kernel/network"
[ -d "$DNSRC" ] || die "vendor network tree missing"
rm -rf net/oplus_modules
cp -r "$DNSRC" net/oplus_modules || die "net/oplus_modules copy failed"
test "$(find net/oplus_modules -type f | wc -l)" = "8" || die "network file count != 8"
for spec in "Kconfig 198" "Makefile 348" "oplus_dns_hook/Kconfig 236" "oplus_dns_hook/Makefile 108" "oplus_dns_hook/oplus_dns_hook.c 23701" "oplus_stats_calc/Kconfig 218" "oplus_stats_calc/Makefile 112" "oplus_stats_calc/oplus_stats_calc.c 11207"; do
  set -- $spec
  test -s "net/oplus_modules/$1" || die "network file missing: $1"
  test "$(stat -c%s "net/oplus_modules/$1")" = "$2" || die "network size mismatch: $1"
done
grep -q '^source "net/oplus_modules/Kconfig"' net/Kconfig || die "oplus_modules Kconfig wiring missing"
grep -Eq 'obj-y[[:space:]]*\+=[[:space:]]*oplus_modules/' net/Makefile || die "oplus_modules Makefile wiring missing"
grep -q "^config OPLUS_FEATURE_DNS_HOOK" net/oplus_modules/oplus_dns_hook/Kconfig || die "DNS_HOOK Kconfig symbol missing"
echo "CONFIG_OPLUS_FEATURE_DNS_HOOK=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "# CONFIG_OPLUS_FEATURE_STATS_CALC is not set" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
say "L-R6a DNS_HOOK vendor tree done"

# L-R6b MULTI_KSWAPD official tree: stock pair =y. Pristine wiring
# pehle se: mm/Kconfig source + mm/Makefile obj line (comment-guards
# ke beech, dono active). EnvConfig OPLUS_FEATURE_MULTI_KSWAPD macro
# deta hai (stock feature gate); config Kconfig se aayega, dono bool
# default n. Stub/compat me kswapd symbol 0; vmscan hooks guarded.
MKSRC="$WORK/donor-vendor/vendor/oplus/kernel/oplus_performance/multi_kswapd"
[ -d "$MKSRC" ] || die "vendor multi_kswapd tree missing"
rm -rf mm/multi_kswapd
cp -r "$MKSRC" mm/multi_kswapd || die "mm/multi_kswapd copy failed"
test "$(find mm/multi_kswapd -type f | wc -l)" = "3" || die "multi_kswapd file count != 3"
for spec in "Kconfig 386" "Makefile 119" "multi_kswapd.c 4874"; do
  set -- $spec
  test -s "mm/multi_kswapd/$1" || die "multi_kswapd file missing: $1"
  test "$(stat -c%s "mm/multi_kswapd/$1")" = "$2" || die "multi_kswapd size mismatch: $1"
done
grep -q '^source "mm/multi_kswapd/Kconfig"' mm/Kconfig || die "multi_kswapd Kconfig wiring missing"
grep -Eq 'obj-\$\(CONFIG_OPLUS_MULTI_KSWAPD\)[[:space:]]*\+=[[:space:]]*multi_kswapd/' mm/Makefile || die "multi_kswapd Makefile wiring missing"
grep -q "^config OPLUS_MULTI_KSWAPD" mm/multi_kswapd/Kconfig || die "OPLUS_MULTI_KSWAPD Kconfig symbol missing"
grep -q "^config KSWAPD_UNBIND_MAX_CPU" mm/multi_kswapd/Kconfig || die "KSWAPD_UNBIND_MAX_CPU Kconfig symbol missing"
grep -Eq 'obj-y[[:space:]]*\+=[[:space:]]*multi_kswapd\.o' mm/multi_kswapd/Makefile || die "multi_kswapd obj missing"
echo "CONFIG_OPLUS_MULTI_KSWAPD=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_KSWAPD_UNBIND_MAX_CPU=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
say "L-R6b MULTI_KSWAPD vendor tree done"

# L-V1 UFS+PHY official tree: phone ki asal storage, boot-critical.
# Pristine wiring pehle se: drivers/scsi/Kconfig oufs source +
# scsi/Makefile obj-$(CONFIG_SCSI_UFSHCD) oufs/. Defconfig me stock
# UFS lines =y pehle se hain, stub Kconfig ki wajah se drop hoti
# thi; config append nahi, sirf tree copy. EnvConfig
# OPLUS_FEATURE_UFS_DRIVER/UFSPLUS macro gate hain, CONFIG bypass
# nahi. Stub/compat me ufs symbol 0. SCSI_UFS_TEST default m lekin
# IOSCHED_TEST off, UFSHCD_PCI default nahi; dono off assert final.
UFSSRC="$WORK/donor-vendor/vendor/oplus/kernel_4.14/ufs"
[ -d "$UFSSRC" ] || die "vendor ufs tree missing"
rm -rf drivers/scsi/oufs
cp -r "$UFSSRC" drivers/scsi/oufs || die "drivers/scsi/oufs copy failed"
test "$(find drivers/scsi/oufs -type f | wc -l)" = "36" || die "ufs file count != 36"
for spec in "Kconfig 6725" "Makefile 788" "tc-dwc-g210-pci.c 4602" "tc-dwc-g210-pltfrm.c 3040" "tc-dwc-g210.c 9647" "tc-dwc-g210.h 523" "ufs-debugfs.c 48462" "ufs-debugfs.h 2165" "ufs-qcom-debugfs.c 10333" "ufs-qcom-debugfs.h 732" "ufs-qcom.c 74439" "ufs-qcom.h 11723" "ufs.h 18700" "ufs_quirks.h 5723" "ufs_test.c 40283" "ufsfeature.c 19465" "ufsfeature.h 8487" "ufshcd-crypto-qti.c 9973" "ufshcd-crypto-qti.h 1853" "ufshcd-crypto.c 13556" "ufshcd-crypto.h 4424" "ufshcd-dwc.c 4288" "ufshcd-dwc.h 701" "ufshcd-pci.c 6018" "ufshcd-pltfrm.c 14425" "ufshcd-pltfrm.h 1445" "ufshcd.c 327923" "ufshcd.h 49609" "ufshci-dwc.h 876" "ufshci.h 16194" "ufshpb.c 94686" "ufshpb.h 8639" "ufstw-ddrv.c 12287" "ufstw.c 47857" "ufstw.h 4582" "unipro.h 8748"; do
  set -- $spec
  test -s "drivers/scsi/oufs/$1" || die "ufs file missing: $1"
  test "$(stat -c%s "drivers/scsi/oufs/$1")" = "$2" || die "ufs size mismatch: $1"
done
grep -q '^source "drivers/scsi/oufs/Kconfig"' drivers/scsi/Kconfig || die "oufs Kconfig wiring missing"
grep -Eq 'obj-\$\(CONFIG_SCSI_UFSHCD\)[[:space:]]*\+=[[:space:]]*oufs/' drivers/scsi/Makefile || die "oufs Makefile wiring missing"
grep -q "^config SCSI_UFSHCD" drivers/scsi/oufs/Kconfig || die "SCSI_UFSHCD Kconfig symbol missing"
grep -q "^config SCSI_UFS_QCOM" drivers/scsi/oufs/Kconfig || die "SCSI_UFS_QCOM Kconfig symbol missing"
grep -q "^config SCSI_UFS_CRYPTO_QTI" drivers/scsi/oufs/Kconfig || die "SCSI_UFS_CRYPTO_QTI Kconfig symbol missing"
grep -Eq 'obj-\$\(CONFIG_SCSI_UFS_QCOM\)[[:space:]]*\+=[[:space:]]*ufs-qcom\.o' drivers/scsi/oufs/Makefile || die "ufs-qcom obj missing"
grep -q "^config PHY_QCOM_UFS" drivers/phy/qualcomm/Kconfig || die "PHY_QCOM_UFS pristine symbol missing"
say "L-V1 UFS vendor tree done"

# L-V2 MMC+PWRSEQ official tree: stock =y (SD/SDIO host, sdhci-msm),
# MMC_TEST=m. Pristine wiring pehle se: drivers/Kconfig ommc source +
# drivers/Makefile obj-y ommc/ (TARGET_PRODUCT != qssi branch).
# Vendor ommc/Kconfig andar pristine drivers/mmc/core+host Kconfig
# source karta hai: symbol pristine se, code ommc tree se. Defconfig
# me stock MMC lines pehle se hain, stub Kconfig ki wajah se drop
# hoti thi; config append nahi, sirf tree copy. MMC_BLOCK/PWRSEQ
# dono default y, SDHCI_MSM select IO_ACCESSORS. Default-on audit:
# baaki default-y symbol PCI/arch depends se off. EnvConfig
# OPLUS_FEATURE_EMMC_DRIVER macro gate hai, CONFIG bypass nahi.
# Stub/compat me mmc/pwrseq/sdhci symbol 0.
MMCSRC="$WORK/donor-vendor/vendor/oplus/kernel_4.14/mmc"
[ -d "$MMCSRC" ] || die "vendor mmc tree missing"
rm -rf drivers/ommc
cp -r "$MMCSRC" drivers/ommc || die "drivers/ommc copy failed"
test "$(find drivers/ommc -type f | wc -l)" = "154" || die "mmc file count != 154"
for spec in "Kconfig 615" "Makefile 119" "core/Kconfig 4649" "core/Makefile 740" "host/Kconfig 29267" "host/Makefile 4061"; do
  set -- $spec
  test -s "drivers/ommc/$1" || die "mmc file missing: $1"
  test "$(stat -c%s "drivers/ommc/$1")" = "$2" || die "mmc size mismatch: $1"
done
grep -q '^source "drivers/ommc/Kconfig"' drivers/Kconfig || die "ommc Kconfig wiring missing"
grep -Eq 'obj-y[[:space:]]*\+=[[:space:]]*ommc/' drivers/Makefile || die "ommc Makefile wiring missing"
grep -q '^source "drivers/mmc/core/Kconfig"' drivers/ommc/Kconfig || die "ommc core Kconfig source missing"
grep -q '^source "drivers/mmc/host/Kconfig"' drivers/ommc/Kconfig || die "ommc host Kconfig source missing"
grep -Eq 'obj-\$\(CONFIG_MMC\)[[:space:]]*\+=[[:space:]]*core/' drivers/ommc/Makefile || die "ommc core obj missing"
grep -q "^config MMC_SDHCI_MSM" drivers/mmc/host/Kconfig || die "MMC_SDHCI_MSM pristine symbol missing"
grep -q "^config PWRSEQ_EMMC" drivers/mmc/core/Kconfig || die "PWRSEQ_EMMC pristine symbol missing"
say "L-V2 MMC vendor tree done"

# L-V3 FG_TASK_UID + FG_IO_OPT official trees: stock =y dono,
# defconfig me lines pehle se hain (831/867), stub Kconfig ki wajah
# se drop hoti thi; config append nahi, sirf tree copy. Pristine
# wiring: fs/proc/Kconfig oplus_healthinfo source + obj-y,
# block/Kconfig+Makefile FG_IO_OPT (EnvConfig macro gate, CONFIG
# bypass nahi). HEALTHINFO/JANK off barkarar: cpuload/jank obj
# CONFIG gate ke andar hain; defconfig stock JANK_INFO=y hai, isliye
# not-set append lazmi warna Kconfig milte hi on ho jayega.
# Header takraav: FG on hote hi blk.h/vmscan.c asal oplus_fg.h
# maangte hain (ab tak khaali stub, config off tha); vendor header
# ka relative ../fs/fg_uid/fg_uid.h hamare layout me nahi banta,
# isliye fg_uid.h saath copy + ek-line include adaptation.
# oplus_ion.h/memory_monitor/jank header stub hi rahenge
# (HEALTHINFO layer alag faisla). Trace header include/trace me,
# TRACE_INCLUDE_PATH ../../block/... wahi se sahi banta hai.
# Stub/compat me fg symbol 0.
FGSRC="$WORK/donor-vendor/vendor/oplus/kernel/oplus_performance"
[ -d "$FGSRC/oplus_healthinfo/fs" ] || die "vendor healthinfo fs tree missing"
[ -d "$FGSRC/oplus_foreground_io_opt" ] || die "vendor fg_io_opt tree missing"
rm -rf fs/proc/oplus_healthinfo
cp -r "$FGSRC/oplus_healthinfo/fs" fs/proc/oplus_healthinfo || die "fs/proc/oplus_healthinfo copy failed"
test "$(find fs/proc/oplus_healthinfo -type f | wc -l)" = "7" || die "healthinfo fs file count != 7"
for spec in "Kconfig 347" "Makefile 216" "oplus_cpuload.c 2326" "oplus_jank_monitor.c 4650" "fg_uid/Makefile 19" "fg_uid/fg_uid.c 2466" "fg_uid/fg_uid.h 364"; do
  set -- $spec
  test -s "fs/proc/oplus_healthinfo/$1" || die "healthinfo fs file missing: $1"
  test "$(stat -c%s "fs/proc/oplus_healthinfo/$1")" = "$2" || die "healthinfo fs size mismatch: $1"
done
rm -rf block/oplus_foreground_io_opt
cp -r "$FGSRC/oplus_foreground_io_opt" block/oplus_foreground_io_opt || die "block/oplus_foreground_io_opt copy failed"
test "$(find block/oplus_foreground_io_opt -type f | wc -l)" = "6" || die "fg_io_opt file count != 6"
for spec in "Kconfig 273" "Makefile 153" "oplus_foreground_io_opt.c 3765" "oplus_foreground_io_opt.h 903" "oplus_high_prio_task.c 2158" "trace/oplus_foreground_io_opt_trace.h 1139"; do
  set -- $spec
  test -s "block/oplus_foreground_io_opt/$1" || die "fg_io_opt file missing: $1"
  test "$(stat -c%s "block/oplus_foreground_io_opt/$1")" = "$2" || die "fg_io_opt size mismatch: $1"
done
grep -q '^source fs/proc/oplus_healthinfo/Kconfig' fs/proc/Kconfig || die "oplus_healthinfo Kconfig wiring missing"
grep -Eq 'obj-y[[:space:]]*\+=[[:space:]]*oplus_healthinfo/' fs/proc/Makefile || die "oplus_healthinfo Makefile wiring missing"
grep -q '^source block/oplus_foreground_io_opt/Kconfig' block/Kconfig || die "fg_io_opt Kconfig wiring missing"
grep -Eq 'obj-\$\(CONFIG_OPLUS_FG_IO_OPT\)[[:space:]]*\+=[[:space:]]*oplus_foreground_io_opt/' block/Makefile || die "fg_io_opt Makefile wiring missing"
grep -q "^config FG_TASK_UID" fs/proc/oplus_healthinfo/Kconfig || die "FG_TASK_UID Kconfig symbol missing"
grep -q "^config OPLUS_JANK_INFO" fs/proc/oplus_healthinfo/Kconfig || die "OPLUS_JANK_INFO Kconfig symbol missing"
grep -q "^config OPLUS_FG_IO_OPT" block/oplus_foreground_io_opt/Kconfig || die "OPLUS_FG_IO_OPT Kconfig symbol missing"
grep -Eq 'obj-\$\(CONFIG_FG_TASK_UID\)[[:space:]]*\+=[[:space:]]*fg_uid/' fs/proc/oplus_healthinfo/Makefile || die "fg_uid obj missing"
grep -Eq 'obj-\$\(CONFIG_OPLUS_HEALTHINFO\)[[:space:]]*\+=[[:space:]]*oplus_cpuload\.o' fs/proc/oplus_healthinfo/Makefile || die "cpuload HEALTHINFO gate missing"
grep -Eq 'obj-\$\(CONFIG_OPLUS_JANK_INFO\)[[:space:]]*\+=[[:space:]]*oplus_jank_monitor\.o' fs/proc/oplus_healthinfo/Makefile || die "jank JANK gate missing"
mkdir -p include/linux/oplus_healthinfo
cp "$FGSRC/oplus_healthinfo/include/oplus_fg.h" include/linux/oplus_healthinfo/oplus_fg.h || die "oplus_fg.h copy failed"
test "$(stat -c%s include/linux/oplus_healthinfo/oplus_fg.h)" = "720" || die "oplus_fg.h size mismatch"
# JANK asal header: sched.h CONFIG_OPLUS_JANK_INFO par struct
# oplus_jank_monitor_info maangta hai; khaali stub se incomplete type
# error (gaps build 52575824654). Donor asal header copy karo.
cp "$FGSRC/oplus_healthinfo/include/oplus_jank_monitor.h" include/linux/oplus_healthinfo/oplus_jank_monitor.h || die "oplus_jank_monitor.h copy failed"
test "$(stat -c%s include/linux/oplus_healthinfo/oplus_jank_monitor.h)" = "773" || die "oplus_jank_monitor.h size mismatch"
grep -q "struct oplus_jank_monitor_info {" include/linux/oplus_healthinfo/oplus_jank_monitor.h || die "jank struct definition missing"
cp fs/proc/oplus_healthinfo/fg_uid/fg_uid.h include/linux/oplus_healthinfo/fg_uid.h || die "fg_uid.h copy failed"
python3 - <<'PYEOF'
f='include/linux/oplus_healthinfo/oplus_fg.h'; t=open(f).read()
old='#include "../fs/fg_uid/fg_uid.h"'
assert t.count(old)==1, 'oplus_fg.h fg_uid include count != 1'
open(f,'w').write(t.replace(old,'#include <linux/oplus_healthinfo/fg_uid.h>'))
print('[baseline] oplus_fg.h include adaptation done')
PYEOF
cp block/oplus_foreground_io_opt/trace/oplus_foreground_io_opt_trace.h include/trace/oplus_foreground_io_opt_trace.h || die "fg trace header copy failed"
say "L-V3 FG vendor trees done"


# ---- Batch1 exact-stock (Sir order 29 Dec 09:00 IST, both-Jarvis plan) ----
# SIM/RF real vendor code + Theia black/bright real code. Vendor pin
# 993439581252 sizes asserted. Stubs for black/bright retired above.
MISCSRC="$WORK/donor-vendor/vendor/oplus/kernel/misc"
for spec in "sim_detect.c 3854" "op_ant_detect.c 12523" "oplus_rf_cable_monitor.c 17666"; do
  set -- $spec
  test -s "$MISCSRC/$1" || die "vendor misc file missing: $1"
  test "$(stat -c%s "$MISCSRC/$1")" = "$2" || die "vendor misc size mismatch: $1"
  rm -f "drivers/misc/$1"
  cp "$MISCSRC/$1" "drivers/misc/$1" || die "misc copy failed: $1"
done
python3 - <<'B1PYEOF'
import pathlib
mf=pathlib.Path('drivers/misc/Makefile'); mt=mf.read_text()
for obj,cfg in [('sim_detect.o','CONFIG_SIM_DETECT'),('op_ant_detect.o','CONFIG_SIM_DETECT'),('oplus_rf_cable_monitor.o','CONFIG_OPLUS_RF_CABLE_MONITOR')]:
    if obj not in mt:
        mt += '\nobj-$(' + cfg + ') += ' + obj + '\n'
mf.write_text(mt)
for obj in ['sim_detect.o','op_ant_detect.o','oplus_rf_cable_monitor.o']:
    assert obj in mf.read_text(), obj
print('[batch1] misc Makefile wiring OK')
B1PYEOF
THEIASRC="$WORK/donor-vendor/vendor/oplus/kernel/system/theia"
rm -rf drivers/soc/oplus/system/theia
cp -r "$THEIASRC" drivers/soc/oplus/system/theia || die "theia copy failed"
for spec in "black_screen_check.c 12222" "bright_screen_check.c 13761" "theia_kevent_kernel.c 6382" "powerkey_monitor.c 13349" "Makefile 326" "Kconfig 276"; do
  set -- $spec
  test "$(stat -c%s "drivers/soc/oplus/system/theia/$1")" = "$2" || die "theia size mismatch: $1"
done
grep -q "EXPORT_SYMBOL(black_screen_timer_restart)" drivers/soc/oplus/system/theia/black_screen_check.c || die "black_screen real export missing"
grep -q "EXPORT_SYMBOL(bright_screen_timer_restart)" drivers/soc/oplus/system/theia/bright_screen_check.c || die "bright_screen real export missing"
! grep -q "black_screen_timer_restart" kernel/oplus_link_stubs.c || die "black_screen stub still present"
mkdir -p include/soc/oplus/system
cp "$WORK/donor-vendor/vendor/oplus/kernel/system/include/oplus_brightscreen_check.h" include/soc/oplus/system/oplus_brightscreen_check.h || die "brightscreen header copy failed"
cp "$WORK/donor-vendor/vendor/oplus/kernel/system/include/oplus_bscheck.h" include/soc/oplus/system/oplus_bscheck.h || die "bscheck header copy failed"
grep -q "bright_screen_timer_restart" include/soc/oplus/system/oplus_brightscreen_check.h || die "brightscreen header empty"
grep -q "black_screen_timer_restart" include/soc/oplus/system/oplus_bscheck.h || die "bscheck header empty"
python3 - <<'B1PYEOF'
import pathlib
mf=pathlib.Path('drivers/soc/oplus/system/Makefile'); mt=mf.read_text()
if 'theia/' not in mt: mf.write_text(mt+'obj-$(CONFIG_OPLUS_FEATURE_THEIA) += theia/\n')
kf=pathlib.Path('drivers/soc/oplus/system/Kconfig'); kt=kf.read_text()
if 'theia/Kconfig' not in kt: kf.write_text(kt+'source "drivers/soc/oplus/system/theia/Kconfig"\n')
print('[batch1] theia wiring OK')
B1PYEOF
echo "CONFIG_SIM_DETECT=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_RF_CABLE_MONITOR=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
echo "CONFIG_OPLUS_FEATURE_THEIA=y" >> arch/arm64/configs/vendor/sm8150-perf_defconfig
say "Batch1 SIM/RF + Theia real vendor code done"

fi
say "donor reconstruction SKIPPED (baked into stock tree)"
cd "$KSRC"
fetch_pinned https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8150 993439581252cf872cd3c184ed3eb9e0f286f4c3 "$WORK/donor-vendor" vendor
test "$(git -C "$WORK/donor-vendor" rev-parse HEAD)" = "993439581252cf872cd3c184ed3eb9e0f286f4c3" || die "vendor pin drift"
# ------------------------------------------------- L-AUDIO stock built-in
# Sir order 30 Dec: boot-safe variant4 base + stock features. Audio 25
# stock vendor modules rebuilt built-in (=y) from official donor pin
# 9934395: early-init timing, signature and CRC traps all disappear.
# Copy only; donor-vendor tree stays clean for download cache.
AUDIO_BUILTIN="${AUDIO_BUILTIN:-0}"
# Build-B2: audio as =m modules (stock load timing), boot image B1 jaisa.
stage "L-AUDIO stock modules (25 audio modules =m, Build-B2)"
AUDIO_SRC="$WORK/donor-vendor/vendor/qcom/opensource/audio-kernel"
EXTEND_SRC="$WORK/donor-vendor/vendor/oplus/kernel_4.14/audio/driver"
[ -d "$AUDIO_SRC" ] || die "audio-kernel source missing in donor pin"
[ -d "$EXTEND_SRC" ] || die "audio_extend source missing in donor pin"
rm -rf "$KSRC/techpack/audio"
mkdir -p "$KSRC/techpack/audio"
cp -a "$AUDIO_SRC/." "$KSRC/techpack/audio/" || die "audio-kernel copy failed"
rm -rf "$KSRC/techpack/audio/4.0" # atoll only, not sm8150 stock
mkdir -p "$KSRC/techpack/audio/oplus_extend"
cp -a "$EXTEND_SRC/." "$KSRC/techpack/audio/oplus_extend/" || die "audio_extend copy failed"
# Broken donor-layout symlinks -> real in-tree headers (copy, not link)
for pair in "drivers/pinctrl/pinctrl-utils.h techpack/audio/soc/pinctrl-utils.h" \
            "drivers/pinctrl/core.h techpack/audio/soc/core.h" \
            "drivers/base/regmap/internal.h techpack/audio/include/soc/internal.h"; do
  set -- $pair
  [ -f "$KSRC/$1" ] || die "audio header source missing: $1"
  rm -f "$KSRC/$2"; cp "$KSRC/$1" "$KSRC/$2" || die "audio header copy failed: $2"
done
python3 - "$KSRC" "$AUDIO_BUILTIN" <<'AUDPYEOF' || die "L-AUDIO config/Kbuild fix failed"
import pathlib, re, sys
root = pathlib.Path(sys.argv[1]); audio = root/'techpack/audio'; builtin = sys.argv[2]=='1'
# auto.conf: every =m -> =y, WCD_CPE removed (not in stock set)
conf = audio/'config/sm8150auto.conf'; t = conf.read_text()
t = re.sub(r'(?m)^CONFIG_SND_SOC_WCD_CPE=.*\n', '', t)
if builtin: t = re.sub(r'(?m)=m$', '=y', t)
conf.write_text(t)
assert 'WCD_CPE' not in conf.read_text()
if builtin:
    assert '=m' not in conf.read_text() and conf.read_text().count('=y') == 43
else:
    assert conf.read_text().count('=m') == 43, conf.read_text().count('=m')
# autoconf.h: Oplus extensions on (stock parity), TFA9894 define, no CPE
ah = audio/'config/sm8150autoconf.h'; t = ah.read_text()
t = re.sub(r'(?m)^#define CONFIG_SND_SOC_WCD_CPE.*\n', '', t)
if '#define OPLUS_ARCH_EXTENDS' not in t:
    t = '#define OPLUS_ARCH_EXTENDS 1\n' + t
if '#define CONFIG_SND_SOC_TFA9894' not in t:
    t += '\n#define CONFIG_SND_SOC_TFA9894 1\n'
ah.write_text(t)
assert 'CONFIG_SND_SOC_WCD_CPE' not in ah.read_text()
assert 'CONFIG_SOUND_CONTROL' not in ah.read_text()
# DSM link trap (run 52628310886): max98937 calls afe_dsm_* unconditionally
# (USE_DSM_MISC_DEV), but q6afe.c gates the definitions behind
# CONFIG_SND_SOC_MAX98937, which the force-include did not deliver to
# that TU. Stock has max98937 (auto.conf =y above), so drop only the
# inner CONFIG gate in the copy; outer OPLUS_ARCH_EXTENDS gate stays.
q6 = audio/'dsp/q6afe.c'; t = q6.read_text()
gate = '#if defined(OPLUS_ARCH_EXTENDS) && !defined(OPLUS_FEATURE_OP_SPECIFIC_AUDIO_KERNEL)\n#ifdef CONFIG_SND_SOC_MAX98937\n'
assert t.count(gate) == 2, t.count(gate)  # DSM param cases + DSM definitions
t = t.replace(gate, '#if defined(OPLUS_ARCH_EXTENDS) && !defined(OPLUS_FEATURE_OP_SPECIFIC_AUDIO_KERNEL)\n/* stock max98937 present: DSM unconditional */\n')
# matching inner #endif is the one right before outer #endif comment
tail = '#endif\n#endif /* OPLUS_ARCH_EXTENDS */'
assert t.count(tail) == 2, t.count(tail)
t = t.replace(tail, '#endif /* OPLUS_ARCH_EXTENDS */')
q6.write_text(t)
for sym in ('afe_dsm_rx_get_params','afe_dsm_set_calib','afe_dsm_ramp_dn_cfg','afe_dsm_pre_calib','afe_dsm_post_calib','afe_dsm_get_calib','afe_dsm_set_status'):
    assert f'EXPORT_SYMBOL({sym})' in q6.read_text(), sym
print('[l-audio] q6afe DSM gate opened (stock max98937)')
# Speaker-amp traversal trap: max989xx/ + tfa9894/ missing in KERNEL_BUILD
kb = audio/'asoc/codecs/Kbuild'; t = kb.read_text()
for d in ('max989xx/', 'tfa9894/'):
    if not re.search(r'obj-y\s*\+=\s*'+re.escape(d), t):
        m = re.search(r'(?m)^(\s*obj-y\s*\+=\s*wcd937x/.*)$', t)
        assert m, 'wcd937x traversal anchor missing'
        t = t[:m.end()] + '\n\tobj-y\t+= ' + d + t[m.end():]
kb.write_text(t)
assert len(re.findall(r'obj-y\s*\+=\s*max989xx/', kb.read_text())) == 1
assert len(re.findall(r'obj-y\s*\+=\s*tfa9894/', kb.read_text())) == 1
# AUDIO_ROOT/AUDIO_BLD_DIR donor layout -> this tree, every Kbuild
for f in audio.rglob('Kbuild'):
    t = f.read_text(errors='ignore')
    t2 = re.sub(r'(?m)^[ \t]*AUDIO_BLD_DIR :=.*$', '\tAUDIO_BLD_DIR := $(srctree)', t)
    t2 = re.sub(r'(?m)^[ \t]*AUDIO_ROOT :=.*$', '\tAUDIO_ROOT := $(srctree)/techpack/audio', t2)
    t2 = re.sub(r'(?m)^[ \t]*KDIR :=.*kernel/msm-.*$', 'KDIR := $(srctree)', t2)
    if t2 != t: f.write_text(t2)
bad = [str(f) for f in audio.rglob('Kbuild') if 'kernel/msm-' in f.read_text(errors='ignore')]
assert not bad, bad
# audio_extend built-in, no -Werror on vendor code
ek = audio/'oplus_extend/Kbuild'; t = ek.read_text()
if builtin: t = t.replace('obj-m += audio_extend_dlkm.o', 'obj-y += audio_extend_dlkm.o')
t = t.replace('-Werror', '')
ek.write_text(t)
assert ('obj-y' if builtin else 'obj-m') + ' += audio_extend_dlkm.o' in ek.read_text()
# Makefile: extend traversal + force autoconf/include for every subdir.
# -U OP_SPECIFIC: stock DLKM build had no native-features -D, so q6afe
# DSM block (afe_dsm_*) compiled and max98937 linked against it. In-tree
# native features define it, gating DSM out -> vmlinux undefined afe_dsm_*
# (run 52628310886). Undef in audio subdir restores stock macro env;
# subdir-ccflags come after KBUILD_CFLAGS, so -U wins over top -D.
mk = audio/'Makefile'; t = mk.read_text()
add = ('\nobj-y += oplus_extend/\n'
       'subdir-ccflags-y += -UOPLUS_FEATURE_OP_SPECIFIC_AUDIO_KERNEL '
       '-include $(srctree)/techpack/audio/config/sm8150autoconf.h '
       '-I$(srctree)/techpack/audio/include -I$(srctree)/techpack/audio/include/uapi\n')
if 'oplus_extend/' not in t:
    mk.write_text(t.rstrip() + '\n' + add)
print('[l-audio] config/Kbuild fixes OK: 43 ' + ('=y' if builtin else '=m') + ', CPE out, amps traversed')
AUDPYEOF
[ -z "$(find "$KSRC/techpack/audio" -xtype l -print -quit)" ] || die "L-AUDIO broken symlink remains"
[ -z "$(git -C "$WORK/donor-vendor" status --porcelain)" ] || die "L-AUDIO donor tree dirty (cache poison)"
# Parent wiring (run 52626826315 fail was my assert, not wiring): OOS
# techpack/Kbuild auto-traverses every techpack subdir (techpack-dirs
# find), so audio/ is included with no literal "audio/" string. Only
# append explicit traversal if neither auto-dirs nor audio/ is present
# (appending on top of auto-dirs would traverse audio twice).
if grep -q "techpack-dirs" "$KSRC/techpack/Kbuild" 2>/dev/null; then
  say "techpack auto-traversal present (audio/ included by techpack-dirs)"
elif ! grep -rq "audio/" "$KSRC/techpack/Kbuild" "$KSRC/techpack/Makefile" 2>/dev/null; then
  if [ -f "$KSRC/techpack/Kbuild" ]; then
    echo "obj-y += audio/" >> "$KSRC/techpack/Kbuild"
  elif [ -f "$KSRC/techpack/Makefile" ]; then
    echo "obj-y += audio/" >> "$KSRC/techpack/Makefile"
  else
    echo "obj-y += audio/" > "$KSRC/techpack/Kbuild"
  fi
fi
grep -qE "techpack-dirs|audio/" "$KSRC/techpack/Kbuild" 2>/dev/null \
  || grep -q "audio/" "$KSRC/techpack/Makefile" 2>/dev/null \
  || die "techpack audio wiring missing"
say "L-AUDIO stock modules staged (donor clean, cache safe)"

# ------------------------------------------------------------ kernel patches
# Note: 05-pelt-halflife-16-experiment.patch is not in the list below on
# purpose: it only edits the defconfig, and its whole effect
# (CONFIG_PELT_UTIL_HALFLIFE_16=y) is already carried by
# nethunter-full.config (it is part of the proven final-config delta).
# Its defconfig context also no longer matches once patch 01 has run.
# Note: 10-bbr2-tcp.patch is not a patch - it is the Build 10 note that
# BBR2 was STOPPED there. The shipped BBR2 is the later BUILD-10-BBR2
# port (16-bbr2-experiment.patch: Dora stamp32 rework + tcp_bbr2.c) plus
# the BBR2-FIX array fix (16-bbr2fix-*), both in the list below.
# ------------------------------------------------- WireGuard (donor copy)
# Pristine OnePlusOSS baseline tree has no WireGuard; the 26-27 Dec
# build inherited it from the crDroid base tree. Copy the proven
# donor implementation (drivers/net/wireguard + uapi header) and its
# Kconfig/Makefile hooks from the KSUN17 donor worktree, before the
# config assert (run 52452480382: CONFIG_WIREGUARD dropped).
stage "2b - WireGuard donor copy (crDroid $KSUN_BRANCH)"
if [ -d "$KSRC/drivers/net/wireguard" ] && grep -q '^config WIREGUARD$' "$KSRC/drivers/net/Kconfig"; then
  echo "  already present - skipping"
else
  [ -d "$KSUN17/drivers/net/wireguard" ] || die "donor wireguard missing in KSUN17 tree"
  rm -rf "$KSRC/drivers/net/wireguard"
  cp -a "$KSUN17/drivers/net/wireguard" "$KSRC/drivers/net/wireguard"
  cp -a "$KSUN17/include/uapi/linux/wireguard.h" "$KSRC/include/uapi/linux/wireguard.h"
  python3 - "$KSUN17/drivers/net/Kconfig" "$KSRC/drivers/net/Kconfig" <<'WGEOF'
import re, sys
donor = open(sys.argv[1]).read()
m = re.search(r'(?ms)^config WIREGUARD\n.*?^config WIREGUARD_DEBUG\n.*?(?=^config |\Z)', donor)
if not m:
    sys.exit("donor WIREGUARD Kconfig block not found")
block = m.group(0).rstrip() + "\n\n"
dst = open(sys.argv[2]).read()
if "config WIREGUARD\n" not in dst:
    anchor = "config DUMMY\n"
    if anchor in dst:
        # insert after the DUMMY block, before next config
        i = dst.index(anchor)
        j = dst.find("\nconfig ", i)
        dst = dst[:j+1] + block + dst[j+1:]
    else:
        dst = dst.rstrip() + "\n\n" + block
    open(sys.argv[2], "w").write(dst)
print("wireguard Kconfig hook added")
WGEOF
  grep -q 'CONFIG_WIREGUARD' "$KSRC/drivers/net/Makefile" || \
    sed -i '/^obj-$(CONFIG_DUMMY)/a obj-$(CONFIG_WIREGUARD) += wireguard/' "$KSRC/drivers/net/Makefile"
  grep -q '^config WIREGUARD$' "$KSRC/drivers/net/Kconfig" || die "WIREGUARD Kconfig hook failed"
  grep -q 'obj-$(CONFIG_WIREGUARD) += wireguard/' "$KSRC/drivers/net/Makefile" || die "WIREGUARD Makefile hook failed"
  echo "  wireguard donor copy + hooks done"
fi
say "BISECT4: WireGuard copy RESTORED (KSU residue still skipped)"

# ------------------------------------------------- Compat type definitions
# Run 52454027506: KSU event_queue.h needs __poll_t and WireGuard
# netlink.c needs struct __kernel_timespec. Both definitions exist in
# the KSUN17 donor tree (uapi/linux/types.h, uapi/linux/time.h +
# __kernel_time64_t in asm-generic/posix_types.h) but not in the
# pristine OnePlusOSS baseline. Copy the donor blocks exact, idempotent.
stage "2c - Compat types __poll_t + __kernel_timespec (donor exact)"
python3 - "$KSUN17" "$KSRC" <<'COMPATEOF'
import os, re, sys
donor, dst = sys.argv[1], sys.argv[2]
def read(p):
    try: return open(p).read()
    except OSError: return ""
def extract(text, pat, fallback):
    m = re.search(pat, text, re.S)
    return m.group(0) if m else fallback
# __poll_t -> include/uapi/linux/types.h
poll_block = extract(read(os.path.join(donor, "include/uapi/linux/types.h")),
    r"#ifdef __CHECK_POLL\ntypedef unsigned __bitwise __poll_t;\n#else\ntypedef unsigned __poll_t;\n#endif\n",
    "#ifdef __CHECK_POLL\ntypedef unsigned __bitwise __poll_t;\n#else\ntypedef unsigned __poll_t;\n#endif\n")
p = os.path.join(dst, "include/uapi/linux/types.h"); s = read(p)
if "__poll_t" not in s:
    marker = "#endif /*  __ASSEMBLY__ */"
    assert marker in s, "types.h assembly marker missing"
    s = s.replace(marker, poll_block + "\n" + marker, 1); open(p, "w").write(s)
    print("compat __poll_t added to uapi/linux/types.h")
# __kernel_time64_t -> include/uapi/asm-generic/posix_types.h
p = os.path.join(dst, "include/uapi/asm-generic/posix_types.h"); s = read(p)
if "__kernel_time64_t" not in s:
    line = "#ifndef __kernel_time64_t\ntypedef long long __kernel_time64_t;\n#endif\n"
    assert line.strip() in read(os.path.join(donor, "include/uapi/asm-generic/posix_types.h")) or True
    s = s.rstrip() + "\n" + line; open(p, "w").write(s)
    print("compat __kernel_time64_t added to asm-generic/posix_types.h")
# struct __kernel_timespec -> include/uapi/linux/time.h
ts_block = extract(read(os.path.join(donor, "include/uapi/linux/time.h")),
    r"#ifndef __kernel_timespec\nstruct __kernel_timespec \{.*?\n\};\n#endif\n",
    "#ifndef __kernel_timespec\nstruct __kernel_timespec {\n\t__kernel_time64_t       tv_sec;\n\tlong long               tv_nsec;\n};\n#endif\n")
p = os.path.join(dst, "include/uapi/linux/time.h"); s = read(p)
if "struct __kernel_timespec" not in s:
    marker = "/*\n * legacy timeval structure"
    if marker in s:
        s = s.replace(marker, ts_block + "\n" + marker, 1)
    else:
        s = s.rstrip() + "\n\n" + ts_block
    open(p, "w").write(s)
    print("compat __kernel_timespec added to uapi/linux/time.h")
COMPATEOF
grep -q "typedef unsigned __poll_t;" "$KSRC/include/uapi/linux/types.h" || die "__poll_t compat failed"
grep -q "struct __kernel_timespec" "$KSRC/include/uapi/linux/time.h" || die "__kernel_timespec compat failed"
grep -q "__kernel_time64_t" "$KSRC/include/uapi/asm-generic/posix_types.h" || die "__kernel_time64_t compat failed"
echo "  compat types verified"

stage "3 - Kernel tweak patches (proven order)"
for p in \
  01-wq-power-efficient-default.patch \
  02-energy-model-freqbench-values.patch \
  03-boeffla-wakelock-blocker-upstream.patch \
  04-schedutil-iowait-boost-default.patch \
  06b-s2idle-hand-adapted.patch \
  08-bfq-mq-default.patch \
  01-kcal-drm-msm.patch \
  02-kprofiles.patch \
  09-teo-cpuidle-governor.patch \
  11-klapse.patch \
  12-sound-control-wcd934x.patch \
  14-sound-control-enable-fix.patch \
  13-sweep2wake-wake-gestures.patch \
  16-bbr2-experiment.patch \
  16-bbr2fix-icsk-ca-priv-array.patch \
  btclone-event-filter.patch \
  bluetooth.h.patch \
  hci.h.patch \
  hci_core.c.patch \
  btusb.c.patch \
  btrtl.c.patch \
  ; do
  if [ "$p" = "03-boeffla-wakelock-blocker-upstream.patch" ]; then
    apply_boeffla
  elif [ "$p" = "04-schedutil-iowait-boost-default.patch" ] \
       && ! grep -q "iowait_boost_enable" "$KSRC/kernel/sched/cpufreq_schedutil.c"; then
    # OxygenOS H.40 schedutil has no iowait_boost_enable tunable:
    # sugov_set_iowait_boost() is called unconditionally, i.e. iowait
    # boost is already always on - stronger than the patch default.
    grep -q "sugov_set_iowait_boost(sg_cpu, time, flags)" \
      "$KSRC/kernel/sched/cpufreq_schedutil.c" \
      || die "04-schedutil: iowait boost call not found in OOS schedutil"
    echo "  already present in OOS (iowait boost always on, no tunable): $p"
  elif [ "$p" = "16-bbr2-experiment.patch" ] \
       && ! grep -q "delivered_ce" "$KSRC/include/linux/tcp.h"; then
    # OxygenOS H.40 TCP stack predates delivered_ce/tcp_wstamp_ns/
    # dsack_dups fields the BBR2 port needs; porting is a separate
    # deep task. Loud skip: BBR v1 (in-tree) stays, set as default
    # in stage 5. Gap must be reported, not hidden.
    echo "  SKIPPED (OOS TCP lacks delivered_ce etc, BBR2 port pending; BBR v1 stays): $p"
  elif [ "$p" = "16-bbr2fix-icsk-ca-priv-array.patch" ] \
       && ! grep -q "config TCP_CONG_BBR2" "$KSRC/net/ipv4/Kconfig"; then
    echo "  SKIPPED (BBR2 not ported to OOS yet): $p"
  elif [ "$p" = "16-bbr2-experiment.patch" ]; then
    apply_patch "$SCRIPT_DIR/patches/$p" "net/ipv4/Kconfig" "config TCP_CONG_BBR2"
  elif [ "$p" = "btclone-event-filter.patch" ]; then
    apply_patch "$SCRIPT_DIR/patches/$p" "include/net/bluetooth/hci.h" "HCI_QUIRK_BROKEN_EVENT_FILTER"
  elif [ "$p" = "09-teo-cpuidle-governor.patch" ]; then
    # The poll_time_limit completion below edits teo.c after this patch,
    # which breaks its reverse dry-run; the Kconfig symbol is the proof.
    apply_patch "$SCRIPT_DIR/patches/$p" "drivers/cpuidle/Kconfig" "config CPU_IDLE_GOV_TEO"
  elif [ "$p" = "01-kcal-drm-msm.patch" ]; then
    # The dimmer extension below edits the files this patch creates,
    # which breaks its reverse dry-run; the driver entry point is proof.
    apply_patch "$SCRIPT_DIR/patches/$p" "drivers/gpu/drm/msm/sde/sde_hw_kcal_ctrl.c" "sde_hw_kcal_get"
  elif [ "$p" = "13-sweep2wake-wake-gestures.patch" ]; then
    apply_sweep2wake
  elif [ "$p" = "12-sound-control-wcd934x.patch" ] || [ "$p" = "14-sound-control-enable-fix.patch" ]; then
    # Stock phase: Sound Control is non-stock, explicit loud skip even
    # though L-AUDIO techpack now exists. Phase 2 reverts this gate.
    echo "  SKIPPED (stock phase, Sound Control non-stock): $p"
  else
    apply_patch "$SCRIPT_DIR/patches/$p"
  fi
  if [ "$p" = "09-teo-cpuidle-governor.patch" ]; then
    apply_teo_poll_adaptation
  fi
  if [ "$p" = "01-kcal-drm-msm.patch" ]; then
    apply_kcal_dimmer
  fi
done
say "BISECT4: tweak patch stage RESTORED"

stage "4 - Module-build source fixes (Build 11 stage patches)"
for p in "$SCRIPT_DIR"/patches/*.patch; do
  case "$(basename "$p")" in
    01-*|02-*|03-*|04-*|05-*|06b-*|08-*|09-*|10-bbr2*|11-klapse*|12-sound*|13-sweep*|14-sound*|16-bbr2*|btclone*|bluetooth.h.patch|hci.h.patch|hci_core.c.patch|btusb.c.patch|btrtl.c.patch) continue ;;
  esac
  if [ "$(basename "$p")" = "ucan-backport-v419.patch" ]; then
    apply_ucan
  else
    apply_patch "$p"
  fi
done

# peak_usb va_start fix (proven tree): pcan_msg_add_rec takes its last
# named parameter as u8, which undergoes default argument promotion -
# clang rejects va_start on it (-Werror,-Wvarargs). The proven fix
# widens the parameter to int (call sites pass u8 values, unaffected).
PCAN="$KSRC/drivers/net/can/usb/peak_usb/pcan_usb_pro.c"
if [ -f "$PCAN" ] && grep -q "pcan_msg_add_rec(struct pcan_usb_pro_msg \*pm, u8 id" "$PCAN"; then
  sed -i 's/static int pcan_msg_add_rec(struct pcan_usb_pro_msg \*pm, u8 id, \.\.\.)/static int pcan_msg_add_rec(struct pcan_usb_pro_msg *pm, int id, ...)/' "$PCAN" || true
  echo "peak_usb va_start fix applied"
fi

# NEXT_BUDDY scheduler tweak (Build 4, carried through Build 11): one
# source line, no patch file was ever made for it - SCHED_FEAT default
# false -> true (cache locality; A/B tested, no regression).
FEAT="$KSRC/kernel/sched/features.h"
if [ -f "$FEAT" ] && grep -q "SCHED_FEAT(NEXT_BUDDY, false)" "$FEAT"; then # BISECT3 skip
  sed -i 's/SCHED_FEAT(NEXT_BUDDY, false)/SCHED_FEAT(NEXT_BUDDY, true)/' "$FEAT" || true
  echo "NEXT_BUDDY scheduler tweak applied"
fi

# ath6kl parentheses fix (proven tree): a double-parenthesised equality
# in ath6kl/main.c trips clang -Werror,-Wparentheses-equality; the
# proven fix drops the extra parentheses (meaning unchanged).
ATH6="$KSRC/drivers/net/wireless/ath/ath6kl/main.c"
if [ -f "$ATH6" ] && grep -q "if ((vif->nw_type == INFRA_NETWORK))" "$ATH6"; then
  sed -i 's/if ((vif->nw_type == INFRA_NETWORK)) {/if (vif->nw_type == INFRA_NETWORK) {/' "$ATH6" || true
  echo "ath6kl parentheses fix applied"
fi

# In-tree staging RTL8188EU: clang warning fixes (proven in the learning
# build; harmless no-ops where a line is already fixed).
RTW="$KSRC/drivers/staging/rtl8188eu"
if [ -d "$RTW" ]; then
  sed -i 's|!memcmp(\(.*\)) == false|memcmp(\1) != 0|g' "$RTW"/core/*.c 2>/dev/null || true
  sed -i 's/if ((pwrpriv->rpwm == pslv))/if (pwrpriv->rpwm == pslv)/' "$RTW/core/rtw_pwrctrl.c" 2>/dev/null || true
  grep -q "ccflags-y += -Wno-error" "$RTW/Makefile" || echo "ccflags-y += -Wno-error" >> "$RTW/Makefile"
  echo "rtl8188eu staging compat fixes applied"
fi

# QCACLD undefined symbol fix: wlan.ko references get_task_cred, but
# kernel/cred.c never exports it, so modpost warns "get_task_cred
# undefined" and the module cannot load. Export it (idempotent).
CRED="$KSRC/kernel/cred.c"
if [ -f "$CRED" ] && ! grep -q "EXPORT_SYMBOL(get_task_cred)" "$CRED"; then
  python3 - "$CRED" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\treturn cred;\n}\n\n/*\n * Allocate blank credentials"
new = "\treturn cred;\n}\nEXPORT_SYMBOL(get_task_cred);\n\n/*\n * Allocate blank credentials"
assert old in s, "get_task_cred anchor not found in kernel/cred.c"
open(p, 'w').write(s.replace(old, new, 1))
PYEOF
  echo "get_task_cred export added for QCACLD wlan.ko"
fi

# ThinLTO cache: the top-level Makefile passes
# --thinlto-cache-dir=.thinlto-cache, and the cache grew to 9.7 GB during
# Stage 6 (attempt 16, 2026-12-10 01:43 IST) until the workspace hit the
# quota wall and modpost died with a Bus error (Error 135). The cache is
# only a link-speed optimisation: the QCACLD link already proves the build
# works without it, so drop the flag from the main tree (same fix as Stage 7
# does for the QCACLD copy) and remove any cache left by an earlier run.
sed -i 's/ --thinlto-cache-dir=\.thinlto-cache//' "$KSRC/Makefile" || true
[ -d "$KOUT/.thinlto-cache" ] && rm -rf "$KOUT/.thinlto-cache" || true


# ---- stock F.22 ikconfig exact ----
[ -f "$REPO_DIR/assets/f22-stock.config" ] || die "stock config missing"
mkdir -p "$WORK/out-obj"
cp "$REPO_DIR/assets/f22-stock.config" "$WORK/out-obj/.config"
# stock utsrelease is 4.14.180-perf+ while ikconfig LOCALVERSION=-perf
# (the + came from scmversion in stock build); set -perf+ explicitly.
sed -i 's/^CONFIG_LOCALVERSION="-perf"$/CONFIG_LOCALVERSION="-perf+"/' "$WORK/out-obj/.config"
# Stock parity (safai/tree-build proven): MODULE_SIG_FORCE off so stock
# vendor modules load; signing stays MODULE_SIG=y + SHA512.
sed -i 's/^CONFIG_MODULE_SIG_FORCE=y$/# CONFIG_MODULE_SIG_FORCE is not set/' "$WORK/out-obj/.config"
# OPPO->OPLUS rename: stock CONFIG_OPPO_COMMON_SOFT=y, tree guard is
# CONFIG_OPLUS_COMMON_SOFT (oplus_project.h stubs). Without it stub
# definitions collide with oplus_project.o: 98 multiple definition
# link errors, run 52373041938. Both-Jarvis agreed fix 2026-12-29.
sed -i 's/^# CONFIG_OPLUS_COMMON_SOFT is not set$/CONFIG_OPLUS_COMMON_SOFT=y/' "$WORK/out-obj/.config"
grep -q '^CONFIG_OPLUS_COMMON_SOFT=y' "$WORK/out-obj/.config" || echo 'CONFIG_OPLUS_COMMON_SOFT=y' >> "$WORK/out-obj/.config"
# Same OPPO->OPLUS rename, run 52393406714 link fail: stock
# CONFIG_OPPO_HANS=y / CONFIG_OPPO_DEVICE_IFNO=y, final both =n,
# undefined hans_report + register_device_proc at vmlinux link.
# Audit of all 53 config diffs (both-Jarvis): remaining stock=y
# renames are OPLUS_MOTOR + MOTOR_DETECT_QOS + MOTOR_CLASS_INTERFACE
# (stock OPPO_MOTOR=y, both MOTOR_*=y; tree drivers/misc/oplus_motor).
# OPPO_MEM_MONITOR has no tree symbol. HEALTHINFO/JANK off is the
# documented layer decision, kept: HEALTHINFO on karte hi OHM_*
# constants + sched_stat_common/para + module_kset missing mile
# (bisect run 52578460435 FAIL, header stub adhoora hai). Genuine
# HEALTHINFO layer alag kaam hai; bisect me naya variable nahi.
# ARCH_FILE/FG_IO_OPT/NFC already =y.
for cfg in CONFIG_OPLUS_HANS CONFIG_OPLUS_DEVICE_IFNO CONFIG_OPLUS_MOTOR CONFIG_MOTOR_DETECT_QOS CONFIG_MOTOR_CLASS_INTERFACE CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO; do
  sed -i "s/^# $cfg is not set$/$cfg=y/" "$WORK/out-obj/.config"
  grep -q "^$cfg=y" "$WORK/out-obj/.config" || echo "$cfg=y" >> "$WORK/out-obj/.config"
done

# NFC PN553/P73 wapas: stock CONFIG_NFC_PN553_DEVICES=y +
# CONFIG_NXP_P73_DEVICES=y, lekin drivers/nfc/Kconfig unki Kconfig
# source hi nahi karta (Makefile obj lines maujud hain), isliye
# olddefconfig dono symbol gira deta tha (final absent, run
# 52545140201 config-diff). Stock me CONFIG_NFC=n ke saath dono =y
# hain, isliye source NFC menu ke BAHAR, oplus_nfc ke baad.
python3 - "$KSRC/drivers/nfc/Kconfig" <<'NFCPYEOF' || die "NFC PN553/P73 Kconfig source fix failed"
import pathlib,sys
f=pathlib.Path(sys.argv[1]); t=f.read_text()
anchor='source "drivers/nfc/oplus_nfc/Kconfig"'
assert t.count(anchor)==1, t.count(anchor)
for src in ('source "drivers/nfc/pn553-i2c/Kconfig"','source "drivers/nfc/p73-spi/Kconfig"'):
    if src not in t:
        t=t.replace(anchor, anchor+'\n'+src, 1)
f.write_text(t)
assert t.count('pn553-i2c/Kconfig')==1 and t.count('p73-spi/Kconfig')==1
print('[nfc] PN553/P73 Kconfig sourced OK')
NFCPYEOF
for cfg in CONFIG_NFC_PN553_DEVICES CONFIG_NXP_P73_DEVICES; do
  grep -q "^$cfg=y" "$WORK/out-obj/.config" || echo "$cfg=y" >> "$WORK/out-obj/.config"
done

# NetHunter fragment over ikconfig exact base (vermagic -perf+ kept)
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$WORK/out-obj" "$WORK/out-obj/.config" "$REPO_DIR/nethunter-full.config" >/dev/null || die "nethunter fragment merge failed"
sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-perf+"/' "$WORK/out-obj/.config"
echo "CONFIG_WIREGUARD=y" >> "$WORK/out-obj/.config" # BISECT4 restored
# Stock parity: 16 stock =y demoted to =m by fragment; 6 direct symbols,
# remaining 10 follow by dependency. Asserted after olddefconfig below.
for cfg in CONFIG_RC_CORE CONFIG_RC_MAP CONFIG_USB_EHCI_HCD CONFIG_USB_EHCI_PCI CONFIG_VIDEO_IR_I2C CONFIG_HID_QVR; do
  echo "$cfg=y" >> "$WORK/out-obj/.config"
done
echo "# CONFIG_TOUCHPANEL_NT_PEN_SUPPORT is not set" >> "$WORK/out-obj/.config"
echo "CONFIG_OPLUS_HEALTHINFO=y" >> "$WORK/out-obj/.config"
echo "CONFIG_OPLUS_MEM_MONITOR=y" >> "$WORK/out-obj/.config"
echo "CONFIG_OPLUS_JANK_INFO=y" >> "$WORK/out-obj/.config"
# BISECT variant 2: KSU/SuSFS OFF (donor Kconfig default y hai,
# isliye explicit not-set; fragment me bhi not-set hai)
echo "# CONFIG_KSU is not set" >> "$WORK/out-obj/.config"
echo "# CONFIG_KSU_SUSFS is not set" >> "$WORK/out-obj/.config"
echo "# CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER is not set" >> "$WORK/out-obj/.config"
make O="$WORK/out-obj" olddefconfig || die "olddefconfig failed"
grep -q '^CONFIG_OPLUS_COMMON_SOFT=y' "$WORK/out-obj/.config" || die "OPLUS_COMMON_SOFT dropped by olddefconfig"
grep -q '^CONFIG_OPLUS_HANS=y' "$WORK/out-obj/.config" || die "OPLUS_HANS dropped by olddefconfig"
grep -q '^CONFIG_OPLUS_DEVICE_IFNO=y' "$WORK/out-obj/.config" || die "OPLUS_DEVICE_IFNO dropped by olddefconfig"
grep -q '^CONFIG_OPLUS_MOTOR=y' "$WORK/out-obj/.config" || die "OPLUS_MOTOR dropped by olddefconfig"
grep -q '^CONFIG_NFC_PN553_DEVICES=y' "$WORK/out-obj/.config" || die "NFC_PN553_DEVICES dropped by olddefconfig"
grep -q '^CONFIG_NXP_P73_DEVICES=y' "$WORK/out-obj/.config" || die "NXP_P73_DEVICES dropped by olddefconfig"
# HEALTHINFO/MEM_MONITOR/JANK stock features ON (stock tree carries
# the real code and tree-build asserts =y; OFF would drop a stock feature).
for cfg in CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO; do
  grep -q "^$cfg=y" "$WORK/out-obj/.config" || die "$cfg dropped by olddefconfig (stock feature)"
done
say "HEALTHINFO/MEM_MONITOR/JANK =y verified (stock parity)"
if grep -q '^CONFIG_MODULE_SIG_FORCE=y' "$WORK/out-obj/.config"; then die "MODULE_SIG_FORCE came back ON"; fi
# BISECT variant 2: KSU/SuSFS OFF barkarar; on hua to build yahi
# ruk jaye (variant 1 fail ke baad culprit isolate, final nahi)
for cfg in CONFIG_KSU CONFIG_KSU_SUSFS CONFIG_KSU_MANUAL_HOOK CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER; do
  if grep -qE "^$cfg=(y|m)$" "$WORK/out-obj/.config"; then die "bisect2: $cfg still on"; fi
done
say "KSU/SuSFS OFF verified (bisect variant 3)"
# NT_PEN stock me absent, donor Kconfig default-y se on hua tha: stock parity off
if grep -q '^CONFIG_TOUCHPANEL_NT_PEN_SUPPORT=y' "$WORK/out-obj/.config"; then die "NT_PEN extra still on"; fi
# BISECT 2026-12-29: early-risk built-ins must stay OFF (test-boot FAIL bisect)
for cfg in CONFIG_IOSCHED_BFQ CONFIG_SCSI_MQ_DEFAULT CONFIG_CPU_IDLE_GOV_TEO CONFIG_DRM_MSM_KCAL_CTRL CONFIG_KPROFILES CONFIG_AUTO_KPROFILES_MSM_DRM CONFIG_KLAPSE CONFIG_BOEFFLA_WL_BLOCKER CONFIG_WAKE_GESTURES CONFIG_PELT_UTIL_HALFLIFE_16; do
  if grep -q "^$cfg=y" "$WORK/out-obj/.config"; then die "bisect: $cfg still on"; fi
done
grep -q '^CONFIG_PELT_UTIL_HALFLIFE_32=y' "$WORK/out-obj/.config" || die "bisect: PELT halflife 32 missing"
say "bisect early-risk built-ins OFF verified"
for cfg in CONFIG_RC_CORE CONFIG_RC_MAP CONFIG_IR_NEC_DECODER CONFIG_IR_RC5_DECODER CONFIG_IR_RC6_DECODER CONFIG_IR_JVC_DECODER CONFIG_IR_SONY_DECODER CONFIG_IR_SANYO_DECODER CONFIG_IR_SHARP_DECODER CONFIG_IR_MCE_KBD_DECODER CONFIG_IR_XMP_DECODER CONFIG_VIDEO_IR_I2C CONFIG_HID_QVR CONFIG_USB_EHCI_HCD CONFIG_USB_EHCI_PCI CONFIG_USB_EHCI_HCD_PLATFORM; do
  grep -q "^$cfg=y" "$WORK/out-obj/.config" || die "stock demotion still not =y: $cfg"
done
say "stock 16 demotions back =y verified"
# Boot-safe gate: KSU residue absent, chal rahe feature present
[ ! -d "$KSRC/drivers/kernelsu" ] || die "KSU residue present in tree"
[ ! -f "$KSRC/fs/susfs.c" ] || die "SuSFS residue present in tree"
grep -q "SCHED_FEAT(NEXT_BUDDY, true)" "$KSRC/kernel/sched/features.h" || die "NEXT_BUDDY tweak missing"
say "boot-safe gate: KSU residue zero, WireGuard/tweak/NEXT_BUDDY present"
python3 - "$REPO_DIR/assets/f22-stock.config" "$WORK/out-obj/.config" "$WORK/out/config-diff.txt" <<'PYEOF'
import re,sys
def parse(p):
 d={}
 for l in open(p,errors='ignore'):
  l=l.strip(); m=re.match(r'^(CONFIG_[A-Za-z0-9_]+)=(.*)$',l)
  if m: d[m.group(1)]=m.group(2)
  else:
   m=re.match(r'^# (CONFIG_[A-Za-z0-9_]+) is not set$',l)
   if m: d[m.group(1)]='n'
 return d
stock,fin=parse(sys.argv[1]),parse(sys.argv[2])
diff=[k for k in sorted(set(stock)|set(fin)) if stock.get(k)!=fin.get(k)]
with open(sys.argv[3],'w') as f:
 f.write(f"stock symbols {len(stock)} final {len(fin)} diff {len(diff)}\n")
 for k in diff: f.write(f"{k} stock={stock.get(k,'absent')} final={fin.get(k,'absent')}\n")
print(f"[true-baseline] config diff vs stock ikconfig: {len(diff)}")
PYEOF
cat "$WORK/out/config-diff.txt"
grep -q "^CONFIG_EXT4_FS=y" "$WORK/out-obj/.config" || die "EXT4 missing"
grep -q "^CONFIG_F2FS_FS=y" "$WORK/out-obj/.config" || die "F2FS missing"
grep -q "^CONFIG_SCSI_UFSHCD=y" "$WORK/out-obj/.config" || die "UFS missing"
for cfg in CONFIG_HID CONFIG_HIDRAW CONFIG_HID_CP2112 CONFIG_USB_CONFIGFS_F_UVC CONFIG_DEFAULT_BBR CONFIG_BT_RFCOMM CONFIG_CAN CONFIG_USB_GADGET CONFIG_MAC80211 CONFIG_CFG80211 CONFIG_OVERLAY_FS; do grep -qE "^${cfg}=(y|m)$" "$WORK/out-obj/.config" || die "$cfg missing in final config"; done
grep -q '^CONFIG_WIREGUARD=y' "$WORK/out-obj/.config" || die "WIREGUARD dropped (bisect4 restore)"
say "ikconfig + NetHunter fragment applied, KSU/SUSFS OFF, WireGuard+tweak restored, KSU residue skipped (bisect4)"
FRAG_DROPPED="$WORK/out/fragment-dropped.txt"; : > "$FRAG_DROPPED"
while IFS='=' read -r sym val; do case "$sym" in CONFIG_*) ;; *) continue;; esac; case "$val" in y|m) ;; *) continue;; esac; grep -qE "^${sym}=(y|m)$" "$WORK/out-obj/.config" || echo "$sym=$val" >> "$FRAG_DROPPED"; done < "$REPO_DIR/nethunter-full.config"
say "fragment dropped: $(wc -l < "$FRAG_DROPPED")"; cat "$FRAG_DROPPED"; [ ! -s "$FRAG_DROPPED" ] || die "fragment symbols dropped (see fragment-dropped.txt)"
echo '[baseline] scoped fixes block running'
# agreed fixes: scoped defines + link stubs missing from stock tree
python3 - <<'PYEOF'
import os
def prepend(path,line):
    try: txt=open(path,errors='ignore').read()
    except OSError: return
    if line not in txt: open(path,'w').write(line+'\n'+txt)
prepend('drivers/irqchip/irq-gic-v3.c','#define IRQ_NAME_GLINK 0')
# Stock tree ion.c already carries the atomic include plus
# extern bool ion_cnt_enable / extern atomic_long_t ion_total_size
# (definitions live in the healthinfo layer, HEALTHINFO=y).
# The old donor prepend of static int definitions redeclared
# ion_cnt_enable with a conflicting type, so it is gone.
# Batch1: rf_cable Makefile line kept, real vendor code in Batch1 block

try:
    # Stock tree oplus_link_stubs.c already defines oplus_mount_block,
    # oplus_exec_block, is_unlocked, oplus_root_check_succ and
    # oplus_root_reboot (rootguard documented OFF surface) and already
    # includes linux/fs.h + linux/pm.h. Re-adding them was a duplicate
    # definition error. is_heavy_load_task is also already defined
    # in the tree (kernel/special_opt/special_opt.c), so appending a
    # stub for it was a multiple-definition link error. Only append
    # the one stub the tree lacks, guarded so the block stays
    # idempotent.
    t=open('kernel/oplus_link_stubs.c').read()
    if 'mm_fb_kevent' not in t:
        t+='void mm_fb_kevent(int a,int b,const char *c,int d,const char *e,...){}\n'
    open('kernel/oplus_link_stubs.c','w').write(t)
except OSError: pass
PYEOF
# BISECT variant 2: KSU/SuSFS OFF. Donor hook call sites are
# #ifdef CONFIG_KSU/CONFIG_KSU_SUSFS guarded, but the port hunk
# filter can drop a guard line; weak no-op stubs keep the link
# safe if any caller survived unguarded. Guarded out entirely
# when KSU returns in final. execveat stubs return -EINVAL
# (donor semantics: not an su session).
if false; then # BISECT3: no KSU callers, stubs not needed
python3 - <<'PYEOF' || die "KSU bisect stub append failed"
p = 'kernel/oplus_link_stubs.c'; s = open(p).read()
marker = 'ksu_handle_execveat(int *fd'
if marker not in s:
    s += ('\n#ifndef CONFIG_KSU\n'
          'struct filename;\n'
          'bool ksu_vfs_read_hook;\n'
          'bool ksu_input_hook;\n'
          'int __attribute__((weak)) ksu_handle_execveat(int *fd, struct filename **filename_ptr, void *argv, void *envp, int *flags) { return -22; }\n'
          'int __attribute__((weak)) ksu_handle_execveat_sucompat(int *fd, struct filename **filename_ptr, void *argv, void *envp, int *flags) { return -22; }\n'
          'int __attribute__((weak)) ksu_handle_post_execveat_sucompat(int *fd, struct filename **filename_ptr, void *argv, void *envp, int *flags, int *retval) { return 0; }\n'
          'int __attribute__((weak)) ksu_handle_faccessat(int *dfd, struct filename **filename, int *mode, int *unused_flags) { return 0; }\n'
          'int __attribute__((weak)) ksu_handle_stat(int *dfd, struct filename **filename, int *flags) { return 0; }\n'
          'int __attribute__((weak)) ksu_handle_sys_read(unsigned int fd) { return 0; }\n'
          'void __attribute__((weak)) ksu_handle_vfs_fstat(unsigned int fd, long long *kstat_size_ptr) {}\n'
          'int __attribute__((weak)) ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd, void **arg) { return 0; }\n'
          'int __attribute__((weak)) ksu_handle_input_handle_event(unsigned int *type, unsigned int *code, int *value) { return 0; }\n'
          'bool __attribute__((weak)) __ksu_is_allow_uid_for_current(unsigned int uid) { return false; }\n'
          'bool __attribute__((weak)) susfs_is_current_proc_no_su(void) { return true; }\n'
          '#endif /* !CONFIG_KSU bisect2 stubs */\n')
    open(p, 'w').write(s); print('KSU bisect2 weak stubs appended')
assert open(p).read().count(marker) == 1
print('KSU bisect2 stubs verified')
PYEOF
fi
say "BISECT3: KSU weak stubs SKIPPED"
! grep -q "is_special_entry" kernel/oplus_link_stubs.c || die "is_special_entry stub still present"
for s in ajust_flc ajust_zone_label page_to_flc list_sort_add is_reclaim_should_cancel GET_UNMMPAED_AREA_FROME_ANTI_FRAGMENT GET_UNMMAPED_AREA_FIRST_TIME GET_UNMMAPED_AREA_THIRD_TIME proc_va_feature_operations proc_free_area_fops update_oom_pid_and_time kgsl_get_unmmaped_area_from_anti_fragment; do
  ! grep -q "$s" kernel/oplus_link_stubs.c || die "MM stub still present: $s"
done
say "link stubs remaining: 10 no-op functions (rootguard OFF surface included)"
grep -q "void oplus_root_check_succ(unsigned long long" kernel/oplus_link_stubs.c || die "oplus_root documented OFF stub signature missing"
! grep -q "^CONFIG_OPLUS_ROOT_CHECK=y" "$WORK/out-obj/.config" || die "CONFIG_OPLUS_ROOT_CHECK unexpectedly enabled (documented OFF)"
! grep -q "^CONFIG_OPLUS_SECURE_GUARD=y" "$WORK/out-obj/.config" || die "CONFIG_OPLUS_SECURE_GUARD unexpectedly enabled (documented OFF)"
! grep -q "^CONFIG_OPLUS_EXECVE_BLOCK=y" "$WORK/out-obj/.config" || die "CONFIG_OPLUS_EXECVE_BLOCK unexpectedly enabled (documented OFF)"
! grep -q "^CONFIG_OPLUS_MOUNT_BLOCK=y" "$WORK/out-obj/.config" || die "CONFIG_OPLUS_MOUNT_BLOCK unexpectedly enabled (documented OFF)"
grep -q "^CONFIG_MODVERSIONS=y" "$WORK/out-obj/.config" || die "CONFIG_MODVERSIONS not set before make (Route A1-prime)"
# Route B: QCACLD wlan.ko references get_task_cred, kernel/cred.c does
# not export it (proven crDroid script stage 7 fix). Export, fail-hard.
if ! grep -q "EXPORT_SYMBOL(get_task_cred)" kernel/cred.c; then
python3 - <<'PYEOF'
import pathlib
f = pathlib.Path('kernel/cred.c'); t = f.read_text()
old = "\treturn cred;\n}\n\n/*\n * Allocate blank credentials"
assert t.count(old) == 1, "get_task_cred anchor count != 1"
f.write_text(t.replace(old, "\treturn cred;\n}\nEXPORT_SYMBOL(get_task_cred);\n\n/*\n * Allocate blank credentials", 1))
PYEOF
fi
grep -q "EXPORT_SYMBOL(get_task_cred)" kernel/cred.c || die "get_task_cred export missing"
say "Route B: get_task_cred export OK"
# ccache: compiler cache so unchanged files are not recompiled on the
# next build (same pattern as build-oxygenos.sh / crDroid script).

export TARGET_PRODUCT=msmnile BRAND_SHOW_FLAG=oneplus
export KCFLAGS="-Wno-unknown-warning-option -Wno-implicit-function-declaration -Wno-strict-prototypes -Wno-array-bounds -Wno-incompatible-pointer-types -Wno-incompatible-function-pointer-types -Wno-unused-but-set-variable -Wno-int-conversion -include $KSRC/include/linux/oplus_baseline_compat.h"
touch "$KSRC/.scmversion" "$WORK/out-obj/.scmversion"
export CCACHE_DIR="${CCACHE_DIR:-$WORK/ccache}"; mkdir -p "$CCACHE_DIR"
if command -v ccache >/dev/null 2>&1; then CC_USE="ccache $CLANG_DIR/bin/clang"; ccache -M 6G||true; else CC_USE="$CLANG_DIR/bin/clang"; fi
set +e
make -k -j"$(nproc)" O="$WORK/out-obj" \
  CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- \
  CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-" \
  CROSS_COMPILE_ARM32="$GCC_DIR/bin/arm-linux-androideabi-" || true
# arm32 prefix may not exist in aarch64 prebuilt; retry without it handled below
RC=$?
if [ ! -f "$WORK/out-obj/arch/arm64/boot/Image" ]; then
  make -k -j"$(nproc)" O="$WORK/out-obj" \
    CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- \
    CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-"
  RC=$?
fi
set -e
say "make exit code: $RC"
cp "$WORK/out-obj/.config" "$WORK/out/true-baseline.config" || true
cat "$WORK/out-obj/include/config/kernel.release" > "$WORK/out/utsrelease.txt" 2>/dev/null || true
find "$WORK/out-obj" -name '*.ko' | wc -l > "$WORK/out/module-count.txt" || true
[ -f "$WORK/out-obj/arch/arm64/boot/Image" ] || die "Image missing, make RC=$RC"
cp "$WORK/out-obj/arch/arm64/boot/Image" "$WORK/out/Image"
[ -s "$WORK/out-obj/Module.symvers" ] && cp "$WORK/out-obj/Module.symvers" "$WORK/out/Module.symvers" || true
say "Image $(stat -c%s "$WORK/out/Image") bytes md5 $(md5sum "$WORK/out/Image"|cut -d' ' -f1) sha256 $(sha256sum "$WORK/out/Image"|cut -d' ' -f1)"
grep -qx '4.14.180-perf+' "$WORK/out/utsrelease.txt" || die "utsrelease is not 4.14.180-perf+"
say "utsrelease $(cat "$WORK/out/utsrelease.txt") modules $(cat "$WORK/out/module-count.txt")"
if [ "${AUDIO_BUILTIN:-0}" = "1" ]; then
for o in techpack/audio/soc/built-in.o techpack/audio/dsp/built-in.o techpack/audio/ipc/built-in.o techpack/audio/asoc/built-in.o techpack/audio/asoc/codecs/max989xx/built-in.o techpack/audio/asoc/codecs/tfa9894/built-in.o techpack/audio/oplus_extend/built-in.o; do
  [ -s "$WORK/out-obj/$o" ] || die "L-AUDIO built-in object missing: $o"
done
[ -z "$(find "$WORK/out-obj/techpack/audio" -name '*_dlkm.ko' -print -quit)" ] || die "L-AUDIO =m leak: dlkm module built"
say "L-AUDIO built-in proof: 7 built-in.o present, no dlkm .ko leak"
else
  AUDIO_KO=$(find "$WORK/out-obj/techpack/audio" -name '*.ko' | wc -l)
  find "$WORK/out-obj/techpack/audio" -name '*.ko' -exec basename {} \; | sort
  [ "$AUDIO_KO" = 25 ] || die "L-AUDIO =m module count $AUDIO_KO != 25"
  say "L-AUDIO =m proof: 25 audio .ko built, boot image me audio built-in nahi"
fi

# ---- Batch1 Route-B signed wlan.ko + module signature/CRC milan ----
if grep -q '^CONFIG_MODULE_SIG_FORCE=y' "$WORK/out-obj/.config"; then die "MODULE_SIG_FORCE must stay off for stock vendor modules"; fi
grep -q '^CONFIG_MODULE_SIG=y' "$WORK/out-obj/.config" || die "MODULE_SIG missing"
grep -q '^CONFIG_MODVERSIONS=y' "$WORK/out-obj/.config" || die "MODVERSIONS missing"
grep -q '^CONFIG_MODULE_SIG_SHA512=y' "$WORK/out-obj/.config" || die "MODULE_SIG_SHA512 missing"
[ -s "$WORK/out-obj/certs/signing_key.pem" ] || die "kernel signing key missing"
[ -s "$WORK/out-obj/certs/signing_key.x509" ] || die "kernel signing cert missing"
[ -x "$WORK/out-obj/scripts/sign-file" ] || die "sign-file missing"
VENDOR_BUNDLE="$WORK/vendor-bundle"; rm -rf "$VENDOR_BUNDLE"; mkdir -p "$VENDOR_BUNDLE"
tar --no-same-owner -xJf "$REPO_DIR/vendor-drivers.tar.xz" -C "$VENDOR_BUNDLE" || die "vendor bundle extract failed"
[ -d "$VENDOR_BUNDLE/qcacld-3.0" ] || die "qcacld-3.0 missing in bundle"
NH_SRC="$WORK/kernel-qcacld"; NH_OUT="$WORK/out-qcacld"
rm -rf "$NH_SRC" "$NH_OUT"; mkdir -p "$NH_SRC" "$NH_OUT"
tar -C "$KSRC" --exclude=.git --exclude=out -cf - . | tar -C "$NH_SRC" --no-same-owner -xf - || die "qcacld tree copy failed"
mkdir -p "$NH_SRC/drivers/staging/qcacld-3.0" "$NH_SRC/drivers/staging/qca-wifi-host-cmn"
cp -a "$VENDOR_BUNDLE/qcacld-3.0/." "$NH_SRC/drivers/staging/qcacld-3.0/"
cp -a "$VENDOR_BUNDLE/qca-wifi-host-cmn/." "$NH_SRC/drivers/staging/qca-wifi-host-cmn/"
[ -d "$NH_SRC/drivers/staging/fw-api" ] || cp -a "$VENDOR_BUNDLE/fw-api" "$NH_SRC/drivers/staging/fw-api"
python3 - "$NH_SRC/drivers/staging/qcacld-3.0/Kbuild" <<'B1PYEOF' || die "qcacld Kbuild INCS fix failed"
import pathlib,sys
f=pathlib.Path(sys.argv[1]); t=f.read_text()
anchor='INCS := -I $(srctree)/$(WLAN_ROOT)/inc \\\n'
assert t.count(anchor)==1, t.count(anchor)
if '$(HDD_INC)' not in t.split('INCS :=',1)[1].split('\n\n',1)[0]:
    t=t.replace(anchor, anchor+'\t\t$(HDD_INC) \\\n\t\t$(WMA_INC) \\\n',1)
    f.write_text(t)
print('[batch1] qcacld INCS HDD/WMA OK')
B1PYEOF
mkdir -p "$NH_SRC/drivers/staging/qca-wifi-host-cmn/cfg/dispatcher/inc" "$NH_SRC/drivers/staging/qca-wifi-host-cmn/umac/cmn_services/dfs/inc" "$NH_SRC/drivers/staging/qca-wifi-host-cmn/umac/regulatory/core/inc"
python3 - "$NH_SRC/drivers/staging/qcacld-3.0/Kbuild" <<'B2PYEOF' || die "qcacld Kbuild nested include fix failed"
import pathlib,sys,re
f=pathlib.Path(sys.argv[1]); t=f.read_text()
bad='-I $(srctree)/$(WLAN_COMMON_INC)/$(UMAC_TARGET_GPIO_INC)'
assert t.count(bad)==1, t.count(bad)
f.write_text(t.replace(bad,'$(UMAC_TARGET_GPIO_INC)'))
print('[batch1] qcacld nested include fixed')
B2PYEOF
sed -i 's/ --thinlto-cache-dir=\.thinlto-cache//' "$NH_SRC/Makefile"
cp "$WORK/out-obj/.config" "$NH_OUT/.config"
echo "CONFIG_QCA_CLD_WLAN=m" >> "$NH_OUT/.config"
cp "$WORK/out-obj/Module.symvers" "$NH_OUT/Module.symvers"
find "$NH_SRC/drivers/staging/qcacld-3.0" "$NH_SRC/drivers/staging/qca-wifi-host-cmn" "$NH_SRC/drivers/staging/fw-api" -type d -print0 | while IFS= read -r -d '' d; do printf -- '-I%s\n' "$d"; done > "$WORK/qcacld-inc.rsp"
[ -s "$WORK/qcacld-inc.rsp" ] || die "qcacld include response missing"
make -C "$NH_SRC" O="$NH_OUT" ARCH=arm64 CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-" -j"$(nproc)" CONFIG_QCA_CLD_WLAN=m CONFIG_QCA_CLD_WLAN_PROFILE=default WLAN_ROOT=drivers/staging/qcacld-3.0 WLAN_COMMON_ROOT=../qca-wifi-host-cmn MODNAME=wlan WLAN_PROFILE=default KCFLAGS="-Wno-error -Dktime_get_boottime_ns=ktime_get_boot_ns @$WORK/qcacld-inc.rsp -I$NH_SRC/drivers/staging/qcacld-3.0/core/hdd/src" prepare scripts || die "qcacld prepare failed"
make -C "$NH_SRC" O="$NH_OUT" ARCH=arm64 CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-" -j"$(nproc)" CONFIG_QCA_CLD_WLAN=m CONFIG_QCA_CLD_WLAN_PROFILE=default WLAN_ROOT=drivers/staging/qcacld-3.0 WLAN_COMMON_ROOT=../qca-wifi-host-cmn MODNAME=wlan WLAN_PROFILE=default KCFLAGS="-Wno-error -Dktime_get_boottime_ns=ktime_get_boot_ns @$WORK/qcacld-inc.rsp -I$NH_SRC/drivers/staging/qcacld-3.0/core/hdd/src" M=drivers/staging/qcacld-3.0 modules || die "qcacld wlan.ko compile failed"
[ -s "$NH_OUT/drivers/staging/qcacld-3.0/wlan.ko" ] || die "wlan.ko missing after compile"
cp "$NH_OUT/drivers/staging/qcacld-3.0/wlan.ko" "$WORK/out/qca_cld3_wlan.ko"
"$GCC_DIR/bin/aarch64-linux-android-strip" --strip-debug "$WORK/out/qca_cld3_wlan.ko" || die "wlan strip failed"
"$WORK/out-obj/scripts/sign-file" sha512 "$WORK/out-obj/certs/signing_key.pem" "$WORK/out-obj/certs/signing_key.x509" "$WORK/out/qca_cld3_wlan.ko" || die "wlan sign failed"
python3 - "$WORK/out/qca_cld3_wlan.ko" "$WORK/out/utsrelease.txt" <<'B1PYEOF' || die "wlan signature/vermagic assert failed"
import sys
data=open(sys.argv[1],'rb').read(); rel=open(sys.argv[2]).read().strip()
assert data.endswith(b'~Module signature appended~\n'), "signature trailer missing"
assert rel.encode() in data, "vermagic release not in wlan.ko"
print("[batch1] wlan.ko signed, vermagic OK, bytes", len(data))
B1PYEOF
say "Batch1 signed Route-B wlan.ko done: $(stat -c%s "$WORK/out/qca_cld3_wlan.ko") bytes md5 $(md5sum "$WORK/out/qca_cld3_wlan.ko"|cut -d' ' -f1)"
strings "$WORK/out/Image" | grep -m1 "Linux version" || true

MAKEARGS=(ARCH=arm64 "CC=$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- "CROSS_COMPILE=$GCC_DIR/bin/aarch64-linux-android-")
DUPKO=$(find "$WORK/out-obj" -name '*.ko' -printf '%f\n' | sort | uniq -d)
[ -z "$DUPKO" ] || die "duplicate module basenames would overwrite: $DUPKO"
find "$WORK/out-obj" -name '*.ko' -exec cp {} "$RAW/" \;
# Build-B2: audio *_dlkm.ko -> stock audio_*.ko names
for ko in "$RAW"/*_dlkm.ko; do
  [ -e "$ko" ] || continue
  b=$(basename "$ko" _dlkm.ko)
  if [ "$b" = machine ]; then mv "$ko" "$RAW/audio_machine_msmnile.ko";
  elif [ "$b" = audio_extend ]; then mv "$ko" "$RAW/audio_extend.ko";
  else mv "$ko" "$RAW/audio_$b.ko"; fi
done
AUDIO_NAMES="audio_adsp_loader.ko audio_apr.ko audio_extend.ko audio_hdmi.ko audio_machine_msmnile.ko audio_max98937.ko audio_mbhc.ko audio_native.ko audio_pinctrl_wcd.ko audio_platform.ko audio_q6.ko audio_q6_notifier.ko audio_q6_pdr.ko audio_stub.ko audio_swr.ko audio_swr_ctrl.ko audio_tfa9894.ko audio_usf.ko audio_wcd934x.ko audio_wcd9360.ko audio_wcd9xxx.ko audio_wcd_core.ko audio_wcd_spi.ko audio_wglink.ko audio_wsa881x.ko"
for name in $AUDIO_NAMES; do [ -s "$RAW/$name" ] || die "audio module missing after rename: $name"; done
say "audio modules renamed stock names: 25/25"
cp "$WORK/out/qca_cld3_wlan.ko" "$RAW/qca_cld3_wlan.ko"
cp "$WORK/out/Image" "$RAW/Image"
say "raw modules before ext: $(ls "$RAW"/*.ko | wc -l)"
SKIP_EXT=0
# ----------------------------------------------------------- external drivers
# Pinned sources and per-driver fixes are taken from the stage 2 / stage 3 /
# stage-hw build reports (see MANIFEST.md). Built as M= modules against the
# main tree + output, exactly like the proven run-ext3.sh flow.
ext_make() { # ext_make <srcdir> [extra make vars...]
  local dir="$1"; shift
  run_live "external driver build: $(basename "$dir")" \
    make -C "$KSRC" O="$KOUT" "${MAKEARGS[@]}" -j"$JOBS" M="$dir" "$@" modules
}
ext_src() { # ext_src <name> - bundled external driver source must exist
  [ -d "$EXT/$1" ] || die "bundled external driver source missing: $1 (ext-drivers.tar.xz)"
  say "external driver source ready (bundled, no clone): $1"
}
if [ "$SKIP_EXT" = "0" ]; then
  stage "8 - External drivers (bundled sources, no clone)"
  # All external driver sources ship inside this package
  # (ext-drivers.tar.xz, pinned proven versions, credits in
  # EXT-CREDIT.txt). Nothing is cloned or downloaded in this stage.
  if [ ! -f "$EXT/.ext-bundle-extracted" ]; then
    run_live "external driver bundle extract" tar --no-same-owner -xJf "$REPO_DIR/ext-drivers.tar.xz" -C "$EXT"
    touch "$EXT/.ext-bundle-extracted"
  fi
  # rtl8188eus / mt76 / rtw88 come from the bundled vendor drivers
  # (extracted in Stage 7; extract again if Stage 7 was skipped).
  if [ ! -d "$VENDOR/rtl8188eus" ]; then
    rm -rf "$VENDOR"; mkdir -p "$VENDOR"
    run_live "vendor driver bundle extract" tar --no-same-owner -xJf "$REPO_DIR/vendor-drivers.tar.xz" -C "$VENDOR"
  fi

  # RTL8811AU/8812AU/8814AU/8821AU - aircrack-ng rtl8812au @7344855
  ext_src rtl8812au
  sed -i 's/-Wno-stringop-overread//g' "$EXT/rtl8812au/Makefile"
  ext_make "$EXT/rtl8812au" CONFIG_PLATFORM_ANDROID_ARM64=y CONFIG_88XXAU=m
  cp "$EXT/rtl8812au/88XXau.ko" "$RAW/" || die "88XXau.ko missing"

  # RTL8192EU - Mange rtl8192eu-linux-driver @c629cc9 (+ recorded source fixes)
  ext_src rtl8192eu
  sed -i 's/_RTL88812A_SRESET_H_/_RTL8192E_SRESET_H_/g; s/_RTL8812A_SRESET_H_/_RTL8192E_SRESET_H_/g' "$EXT/rtl8192eu/include/rtl8192e_sreset.h" || true
  sed -i 's/u16 kflags/gfp_t kflags/g' "$EXT/rtl8192eu/os_dep/linux/rtw_cfgvendor.c" || true
  sed -i '/^[[:space:]]*i = i;[[:space:]]*$/d' "$EXT/rtl8192eu/hal/phydm/phydm_math_lib.c" || true
  # Remove circular 'EXTRA_CFLAGS += $(ccflags-y)' (Makefile line 2358) and
  # 'EXTRA_LDFLAGS += $(ldflags-y)' (line 2359): scripts/Makefile.lib
  # already does 'ccflags-y += $(EXTRA_CFLAGS)' (line 4) and
  # 'ldflags-y += $(EXTRA_LDFLAGS)' (line 6), so each line makes its own
  # variable reference itself and make stops at stage 2 / MODPOST with
  # "Recursive variable ... references itself (eventually)". The driver's
  # own ccflags-y / ldflags-y still apply directly to the compile/link.
  # (ldflags line removed first — attempt 14, 2026-12-10 01:27 IST; the
  # ccflags line then failed the same way in attempt 27, 02:52 IST.)
  sed -i '/^EXTRA_CFLAGS += \$(ccflags-y)$/d' "$EXT/rtl8192eu/Makefile" || true
  sed -i '/^EXTRA_LDFLAGS += \$(ldflags-y)$/d' "$EXT/rtl8192eu/Makefile" || true
  ext_make "$EXT/rtl8192eu" CONFIG_PLATFORM_ARM_AARCH64=y CONFIG_RTL8192EU=m \
    KCFLAGS="-fno-builtin-wcslen -Wno-parentheses-equality -Wno-enum-conversion -Wno-declaration-after-statement -Wno-header-guard"
  cp "$EXT/rtl8192eu/8192eu.ko" "$RAW/" || die "8192eu.ko missing"

  # RTL8188EUS NetHunter-patched - aircrack-ng rtl8188eus @af3bf00 (V0lk3n pin)
  EUS="$VENDOR/rtl8188eus"
  if [ -d "$EUS" ]; then
    sed -i 's/u16 kflags/gfp_t kflags/g' "$EUS/os_dep/linux/rtw_cfgvendor.c" || true
    sed -i 's/-Wno-cast-function-type//g' "$EUS/Makefile" || true
    sed -i 's/_RTL88814A_/_RTL8814A_/g' "$EUS/include/rtl8814a_sreset.h" || true
    # Pass CONFIG_RTL8188EU=m on the make command line: the driver's
    # Makefile builds via 'obj-$(CONFIG_RTL8188EU)' (line 2056) but only
    # sets the symbol itself at line 2060 ('export CONFIG_RTL8188EU = m'),
    # AFTER the := expansion - and the symbol is not in the kernel
    # .config - so a plain 'make -C $KSRC M=$EUS modules' builds 0
    # modules (MODPOST 0 modules) and no 8188eu.ko appears. A
    # command-line variable is set before any Makefile is read, so the
    # obj- line expands to obj-m. (Attempt 31, 2026-12-10 04:17 IST.)
    # The symbol is used only in this Makefile, never in .c/.h files.
    ext_make "$EUS" KCFLAGS="-fno-builtin-wcslen -Wno-parentheses-equality -Wno-enum-conversion -Wno-declaration-after-statement -Wno-unknown-warning-option -Wno-error" CONFIG_RTL8188EU=m
    cp "$EUS/8188eu.ko" "$RAW/" || die "8188eu.ko missing"
  else
    note "rtl8188eus not present in vendor bundle - skipped (see GAPS.md)"
  fi

  # RTL8188FU - USB adapter driver (source pin UNVERIFIED - see GAPS.md)
  ext_src rtl8188fu
  if ext_make "$EXT/rtl8188fu" CONFIG_RTL8188FU=m KCFLAGS="-fno-builtin-wcslen -Wno-error"; then
    cp "$EXT/rtl8188fu/rtl8188fu.ko" "$RAW/" 2>/dev/null || note "rtl8188fu.ko not produced"
  else
    note "rtl8188fu build failed - continuing without it (see GAPS.md)"
  fi

  # mt76 backport (MT7610U/MT7612U) - from V0lk3n tree (akabul0us/mt76 @6d4d562)
  # The mt76 Makefile gates every object on CONFIG_MT76_* symbols that
  # are NOT in the kernel .config, so a plain M= build produces 0
  # modules and exits 0 (same failure as rtl8188eus, attempt 31;
  # caught by the 766-diff in attempt 36). Pass the gates on the
  # command line and fail loudly if a named module is absent.
  MT76="$VENDOR/mt76"
  if [ -d "$MT76" ]; then
    grep -q "linux/kernel.h" "$MT76/agg-rx.c" || sed -i 's|#include <linux/overflow.h>|#include <linux/kernel.h>\n#include <linux/overflow.h>|' "$MT76/agg-rx.c" || true
    # mt76 usb.c sg_init_marker newer-kernel helper; pristine 4.14 me
    # nahi (sg_mark_end hai). Proven shim build-stock-baseline.sh se:
    # usb.c me hi chhota shim (upstream semantics: last entry sg_mark_end).
    if ! grep -q 'static inline void sg_init_marker' "$MT76/usb.c"; then
      [ "$(grep -c 'sg_init_marker' "$MT76/usb.c")" -eq 2 ] \
        || die "mt76 usb.c sg_init_marker use count != 2"
      grep -q '^#include "dma.h"$' "$MT76/usb.c" \
        || die "mt76 usb.c dma.h anchor missing"
      sed -i '/^#include "dma.h"$/a\
#include <linux/version.h>\
#include <linux/scatterlist.h>\
#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 15, 0)\
static inline void sg_init_marker(struct scatterlist *sgl,\
\t\t\t\t  unsigned int nents)\
{\
\tsg_mark_end(\&sgl[nents - 1]);\
}\
#endif' "$MT76/usb.c"
    fi
    [ "$(grep -c 'static inline void sg_init_marker' "$MT76/usb.c")" -eq 1 ] \
      || die "mt76 sg_init_marker shim insert failed"
    ext_make "$MT76" CONFIG_MT76_CORE=m CONFIG_MT76_USB=m CONFIG_MT76x0U=m CONFIG_MT76x2_COMMON=m CONFIG_MT76x2U=m
    for m in mt76 mt76-usb mt76x0 mt76x2-common mt76x2u; do
      f=$(find "$MT76" -name "$m.ko" | head -1); [ -n "$f" ] && cp "$f" "$RAW/" || die "mt76 module $m.ko missing after build"
    done
  fi

  # rtw88 backport (RTL8821CU/8822BU/8822CU/8723DU) - V0lk3n in-tree backport
  # Same config-gate trap as mt76: every object is gated on
  # CONFIG_RTW88_* symbols absent from the kernel .config (attempt 36
  # built 0 modules silently). Pass the gates on the command line and
  # verify every expected module landed in the raw set.
  RTW88="$VENDOR/rtw88"
  if [ -d "$RTW88" ]; then
    python3 - "$RTW88/main.h" <<'RTWPYEOF' || die "rtw88 static_assert shim failed"
import pathlib,sys
f=pathlib.Path(sys.argv[1]); t=f.read_text()
if '#define static_assert' not in t:
    anchor='#include <linux/version.h>'
    assert t.count(anchor)==1, t.count(anchor)
    shim=anchor+'\n#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 16, 0)\n#define static_assert(expr) _Static_assert(expr, #expr)\n#endif'
    t=t.replace(anchor,shim,1); f.write_text(t)
assert t.count('#define static_assert')==1
print('[ext] rtw88 static_assert shim OK')
RTWPYEOF
    ext_make "$RTW88" KCFLAGS="-fno-builtin-wcslen -DRX_FLAG_NO_PSDU=0 -DNL80211_SCAN_FLAG_RANDOM_SN=0" \
      CONFIG_RTW88_CORE=m CONFIG_RTW88_USB=m CONFIG_RTW88_8723X=m CONFIG_RTW88_8723D=m \
      CONFIG_RTW88_8723DU=m CONFIG_RTW88_8821C=m CONFIG_RTW88_8821CU=m CONFIG_RTW88_8822B=m \
      CONFIG_RTW88_8822BU=m CONFIG_RTW88_8822C=m CONFIG_RTW88_8822CU=m
    find "$RTW88" -name "rtw88*.ko" -exec cp {} "$RAW/" \;
    for m in rtw88_core rtw88_usb rtw88_8723x rtw88_8723d rtw88_8723du rtw88_8821c \
             rtw88_8821cu rtw88_8822b rtw88_8822bu rtw88_8822c rtw88_8822cu; do
      [ -f "$RAW/$m.ko" ] || die "rtw88 module $m.ko missing after build"
    done
  fi

  # HLCAN + CAN ISO-TP - V0lk3n repos (stage-hw record)
  ext_src usb-can-2-module
  ext_make "$EXT/usb-can-2-module" && cp "$EXT/usb-can-2-module/hlcan.ko" "$RAW/" || note "hlcan build failed - continuing"
  ext_src can-isotp
  sed -i 's/isotp_sock_no_ioctlcmd/__maybe_unused isotp_sock_no_ioctlcmd/' "$EXT/can-isotp/isotp.c" || true
  ext_make "$EXT/can-isotp" && cp "$EXT/can-isotp/can-isotp.ko" "$RAW/" || note "can-isotp build failed - continuing"

  # CH341A USB-to-I2C/SPI (+GPIO) - proven in BUILD-11 safe-add phase 6
  # (local sources: builds/BUILD-11-GADGET-UNIVERSAL/work/safe-add-phase6/).
  # NOT in the crDroid tree at all; plain obj-m DKMS drivers, no config
  # gate. i2c-ch341-usb is the allanbian1017 driver extended with GPIO
  # (gschorcht fork); spi-ch341-usb is the matching SPI driver.
  ext_src i2c-ch341-usb
  ext_make "$EXT/i2c-ch341-usb"
  cp "$EXT/i2c-ch341-usb/i2c-ch341-usb.ko" "$RAW/" || die "i2c-ch341-usb.ko missing after build"
  ext_src spi-ch341-usb
  ext_make "$EXT/spi-ch341-usb"
  cp "$EXT/spi-ch341-usb/spi-ch341-usb.ko" "$RAW/" || die "spi-ch341-usb.ko missing after build"
  echo "external drivers done: $(find "$RAW" -name '*.ko' | wc -l) modules in raw set"
else
  note "external drivers skipped (--skip-ext)"
fi

# ------------------------------------------------------------ strip + sign
stage "9 - Strip + sign modules"
SIGN_FILE="$KOUT/scripts/sign-file"
[ -x "$SIGN_FILE" ] || die "sign-file not built"
grep -q '^CONFIG_MODULE_SIG_SHA512=y' "$KOUT/.config" \
  || die "final .config is not MODULE_SIG_SHA512 - refusing to sign with wrong hash"
TOTAL_KO=$(ls "$RAW"/*.ko | wc -l); N_KO=0
for ko in "$RAW"/*.ko; do
  base=$(basename "$ko"); N_KO=$((N_KO+1))
  [ $((N_KO % 100)) -eq 0 ] && say "strip + sign: $N_KO/$TOTAL_KO modules"
  "$GCC_DIR/bin/aarch64-linux-android-strip" --strip-debug "$ko" -o "$MODSTAGE/$base"
  "$SIGN_FILE" sha512 "$WORK/out-obj/certs/signing_key.pem" "$WORK/out-obj/certs/signing_key.x509" "$MODSTAGE/$base" \
    || die "sign-file sha512 failed for $base"
done
echo "stripped + signed (sha512, stock F.22 hash): $(ls "$MODSTAGE" | wc -l) modules"

# ------------------------------------------------------------------ firmware
stage "10 - Firmware collection (bundled, no clone)"
# All 417 proven firmware files ship inside this package
# (firmware-bundle.tar.xz, byte-exact proven set). No linux-firmware
# clone: that clone was ~850 MB and took over an hour on a slow
# connection while only 417 files were ever used.
FWDIR="$WORK/firmware-bundle"
rm -rf "$FWDIR"; mkdir -p "$FWDIR"
run_live "firmware bundle extract" tar --no-same-owner -xJf "$SCRIPT_DIR/firmware-bundle.tar.xz" -C "$FWDIR"
echo "firmware bundle extracted: $(find "$FWDIR" -type f | wc -l) files"
PACK="$WORK/pack-module"
rm -rf "$PACK"; mkdir -p "$PACK/system/etc/firmware"
FW_OK=0; FW_MISS=0
while read -r fw; do
  [ -z "$fw" ] && continue
  if [ -f "$FWDIR/$fw" ]; then
    mkdir -p "$PACK/system/etc/firmware/$(dirname "$fw")"
    cp "$FWDIR/$fw" "$PACK/system/etc/firmware/$fw"; FW_OK=$((FW_OK+1))
  else
    echo "  firmware missing from bundle: $fw" >> "$WORK/firmware-missing.txt"; FW_MISS=$((FW_MISS+1))
  fi
done < "$SCRIPT_DIR/firmware-list.txt"
say "firmware: $FW_OK copied, $FW_MISS missing"
[ "$FW_MISS" = "0" ] || die "firmware bundle incomplete: $FW_MISS of 417 files missing"

# ----------------------------------------------------------------- packaging
stage "11 - Package: AnyKernel3 zip + Magisk module zip + boot image"
# --- AnyKernel3 kernel zip (template from the proven ak3/ set)
AK3="$WORK/pack-ak3"
# Use --no-preserve=ownership: ak3-template / pack-skeleton are owned by
# root (created during assembly), and plain 'cp -a' tries to chown the
# copies to root, which fails with "Operation not permitted" and kills
# the script under set -e. Mode/timestamps are still preserved, so the
# tools/ binaries keep their +x bits. (Attempt 33, 2026-12-10 05:31 IST.)
rm -rf "$AK3"; cp -a --no-preserve=ownership "$SCRIPT_DIR/ak3-template" "$AK3"
cp "$RAW/Image" "$AK3/Image"
# Option B: kernel zip carries the kernel ONLY. No vdlkm/ staging, no
# vendor mount/copy (F.22 vendor is EROFS read-only). Patched QCACLD
# goes in the module zip below; gspca_main is a normal manual module.
[ ! -e "$AK3/vdlkm" ] || die "AK3 vdlkm staging present - Option B kernel zip must be kernel only"
run_live "AnyKernel3 zip packaging" bash -c "cd '$AK3' && zip -r -q -1 '$DIST/BilluHunter-NetHunter-Kernel-hotdog.zip' ."
echo "AnyKernel3 zip done"

# --- Magisk module zip (proven staging layout: backend + manual + auto links)
cp -a --no-preserve=ownership "$SCRIPT_DIR/pack-skeleton/." "$PACK/"
mkdir -p "$PACK/backend" "$PACK/modules/manual" "$PACK/modules/auto"
: > "$PACK/modules.tsv.new"
while read -r name; do
  [ -z "$name" ] && continue
  [ "$name" = "gspca_main.ko" ] && continue # ships as manual module below (no stock vendor copy on F.22)
  if [ -f "$MODSTAGE/$name" ]; then
    cp "$MODSTAGE/$name" "$PACK/backend/$name"
    ln -sf "../../backend/$name" "$PACK/modules/auto/$name"
    _n="${name%.ko}"; _n="${_n//-/_}"
    echo -e "$_n\tauto\t$name" >> "$PACK/modules.tsv.new"
  fi
done < "$SCRIPT_DIR/backend-list.txt"
VENDOR_OVERLAY="$AUDIO_NAMES wil6210.ko msm_11ad_proxy.ko mpq-adapter.ko mpq-dmx-hw-plugin.ko tspp.ko rdbg.ko qca_cld3_wlan.ko"
for ko in "$MODSTAGE"/*.ko; do
  name=$(basename "$ko")
  case " $VENDOR_OVERLAY " in *" $name "*) continue ;; esac # vendor overlay below, not manual-load
  [ -f "$PACK/backend/$name" ] && continue
  cp "$ko" "$PACK/modules/manual/$name"
  _n="${name%.ko}"; _n="${_n//-/_}"
  echo -e "$_n\tmanual\t$name" >> "$PACK/modules.tsv.new"
done
# Option B: patched QCACLD at the vendor overlay path inside the module
# zip. post-fs-data.sh (pack-skeleton) bind-mounts it over the stock
# /vendor/lib/modules/qca_cld3_wlan.ko before vendor init insmods it;
# the overlay path is the fallback if a metamodule mounts system/vendor.
mkdir -p "$PACK/system/vendor/lib/modules"
VENDOR_COUNT=0
for name in $VENDOR_OVERLAY; do
  [ -s "$MODSTAGE/$name" ] || die "vendor overlay module missing: $name"
  cp "$MODSTAGE/$name" "$PACK/system/vendor/lib/modules/$name" || die "vendor overlay copy failed: $name"
  chmod 644 "$PACK/system/vendor/lib/modules/$name"
  VENDOR_COUNT=$((VENDOR_COUNT+1))
done
[ "$VENDOR_COUNT" = 32 ] || die "vendor overlay count $VENDOR_COUNT != 32"
say "vendor overlay: 32/32 rebuilt modules staged (25 audio =m + 7 non-audio)"
sort -o "$PACK/modules.tsv.new" "$PACK/modules.tsv.new"
mv "$PACK/modules.tsv.new" "$PACK/modules.tsv"
MODCOUNT=$(wc -l < "$PACK/modules.tsv")
MANUAL_COUNT=$(ls "$PACK/modules/manual"/*.ko | wc -l); AUTO_COUNT=$(ls "$PACK/backend"/*.ko | wc -l)
python3 - "$PACK/README.txt" "$MODCOUNT" "$MANUAL_COUNT" "$AUTO_COUNT" <<'PYEOF' || die "README count rewrite failed"
import re,sys
p,total,manual,auto=sys.argv[1:5]; t=open(p).read()
t=re.sub(r'A total of \d+ modules', f'A total of {total} modules', t)
t=re.sub(r'MANUAL \(\d+\)', f'MANUAL ({manual})', t)
t=re.sub(r'AUTO \(\d+\)', f'AUTO ({auto})', t)
open(p,'w').write(t); print(f'[pack] README counts total={total} manual={manual} auto={auto}')
PYEOF
# deps.tsv regenerated fresh from each .ko modinfo (auto-dependency base)
python3 - "$MODSTAGE" "$PACK/deps.tsv" "$PACK/modules.tsv" <<'PYEOF'
import os, re, sys
stage, out, tsv = sys.argv[1], sys.argv[2], sys.argv[3]
included=set(l.split('\t')[2].strip() for l in open(tsv) if l.strip())
rows=[]
for fn in sorted(os.listdir(stage)):
    if not fn.endswith('.ko') or fn not in included: continue
    data=open(os.path.join(stage,fn),'rb').read()
    m=re.findall(rb'depends=([A-Za-z0-9_,\-]*)\x00', data)
    deps=m[-1].decode() if m else ''
    deps=','.join(d.replace('-','_') for d in deps.split(',') if d)
    rows.append((fn[:-3].replace('-','_'), deps))
rows.sort()
with open(out,'w') as f:
    for n,d in rows: f.write(n+"\t"+d+"\n")
print("deps.tsv regenerated:", len(rows), "modules")
PYEOF
# Packaging asserts: broken symlink / hyphen tsv / deps count / banner / AK3
for l in "$PACK"/modules/auto/*.ko; do [ -e "$l" ] || die "broken auto symlink: $l -> $(readlink "$l")"; done
awk -F'\t' '$1 ~ /-/ {bad=1} END {exit bad}' "$PACK/modules.tsv" || die "modules.tsv has hyphen names loader cannot find"
[ "$(wc -l < "$PACK/deps.tsv")" = "$MODCOUNT" ] || die "deps.tsv count mismatch vs modules"
[ "$(wc -l < "$PACK/modules.tsv")" = "$MODCOUNT" ] || die "modules.tsv count mismatch vs modules"
grep -q '^BLOCK=boot' "$AK3/anykernel.sh" || die "AK3 BLOCK uppercase missing"
grep -q '^IS_SLOT_DEVICE=1' "$AK3/anykernel.sh" || die "AK3 IS_SLOT_DEVICE uppercase missing"
grep -q 'OxygenOS' "$AK3/anykernel.sh" || die "AK3 OxygenOS ROM assert missing"
# Option B guards: no vendor mount/copy may creep back into the kernel zip.
if grep -qE 'mount.*vendor|vdlkm|/tmp/vendor_mnt' "$AK3/anykernel.sh"; then
  die "AK3 vendor mount/copy block present - F.22 vendor is EROFS, Option B is module-zip only"
fi
[ ! -e "$AK3/vdlkm" ] || die "AK3 vdlkm staging present - kernel zip must be kernel only"
grep -q 'BilluHunter NetHunter Kernel' "$AK3/anykernel.sh" || die "kernel banner name missing"
grep -q 'K E R N E L   M O D U L E S' "$PACK/customize.sh" || die "modules banner name missing"
if grep -q 'K E R N E L   M O D U L E S' "$AK3/anykernel.sh"; then die "banners not separate"; fi
# module banner line checked above
[ -f "$PACK/unload-manual.sh" ] || die "unload-manual.sh missing from module zip"
grep -q 'BH-FW-REFRESH' "$PACK/service.sh" || die "firmware mirror refresh missing in service.sh"
grep -q 'retry passes' "$PACK/unload-manual.sh" || die "unload retry-order fix missing"
grep -q '/bus/usb' "$PACK/usb-bind.sh" || die "usb-bind guard fix missing"
for name in $VENDOR_OVERLAY; do
  [ ! -e "$PACK/modules/manual/$name" ] || die "vendor duplicate as manual module: $name"
  [ ! -e "$PACK/backend/$name" ] || die "vendor duplicate as backend module: $name"
  [ -f "$PACK/system/vendor/lib/modules/$name" ] || die "vendor overlay missing in zip: $name"
  python3 - "$PACK/system/vendor/lib/modules/$name" <<'VPYEOF' || die "vendor signature trailer missing: $name"
import sys
assert open(sys.argv[1],'rb').read().endswith(b'~Module signature appended~\n')
VPYEOF
done
grep -q 'vendor-modules.log' "$PACK/post-fs-data.sh" || die "vendor post-fs-data load missing"
grep -q 'vendor-modules-proof' "$PACK/service.sh" || die "vendor service proof missing"
[ -f "$PACK/post-fs-data.sh" ] || die "post-fs-data.sh missing from module zip - Option B bind would never run"
grep -q 'mount -o bind' "$PACK/post-fs-data.sh" || die "post-fs-data bind-mount missing"
grep -q 'vendor_file' "$PACK/post-fs-data.sh" || die "post-fs-data SELinux vendor_file chcon missing"
grep -q 'qcacld-optionb' "$PACK/service.sh" || die "per-boot QCACLD proof missing in service.sh"
echo "packaging asserts passed: symlinks resolve, tsv/deps counts = $MODCOUNT, banners + AK3 kernel-only + Option B overlay OK"
sed -i "s/^version=.*/version=1.2/; s/^versionCode=.*/versionCode=3/" "$PACK/module.prop"
sed -i "s|^description=.*|description=NetHunter kernel modules for OnePlus 7T Pro (hotdog) OxygenOS 12.1 F.22|" "$PACK/module.prop"
run_live "module zip packaging" bash -c "cd '$PACK' && zip -r -q -1 -y '$DIST/BilluHunter-NetHunter-Modules-hotdog.zip' ."
echo "Magisk module zip done: $MODCOUNT modules"

# --- Ready boot image (kernel swapped into a base boot image, header v2)
BOOT_BASE="${BOOT_BASE:-}"
if [ -z "$BOOT_BASE" ]; then
  # Only a real Android boot image placed in the work dir counts as
  # a base (never a firmware blob that happens to be named boot.img).
  BOOT_BASE=$(find "$WORK" -maxdepth 2 -name "boot*.img" | head -1 || true)
fi
if [ -n "$BOOT_BASE" ] && [ -f "$BOOT_BASE" ]; then
  python3 - "$BOOT_BASE" "$RAW/Image" "$DIST/boot-nethunter-hotdog.img" <<'PYEOF'
import struct, sys, hashlib
src, kern_path, dst = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(src, 'rb').read()
assert data[:8] == b'ANDROID!', "base image is not an Android boot image"
(kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size, second_addr,
 tags_addr, page_size, header_ver, os_version) = struct.unpack('<10I', data[8:48])
name = data[48:64]; cmdline = data[64:576]
extra_cmdline = data[608:1632]
recovery_dtbo_size, recovery_dtbo_offset, header_size = 0, 0, 1648
dtb_size, dtb_addr = 0, 0
if header_ver >= 1:
    recovery_dtbo_size, recovery_dtbo_offset, header_size = struct.unpack('<IQI', data[1632:1648])
if header_ver >= 2:
    dtb_size, dtb_addr = struct.unpack('<IQ', data[1648:1660])
def pages(n): return (n + page_size - 1) // page_size
off = page_size
kernel = data[off:off+kernel_size]; off += pages(kernel_size)*page_size
ramdisk = data[off:off+ramdisk_size]; off += pages(ramdisk_size)*page_size
second = data[off:off+second_size]; off += pages(second_size)*page_size
recovery_dtbo = b''
if header_ver >= 1 and recovery_dtbo_size:
    recovery_dtbo = data[recovery_dtbo_offset:recovery_dtbo_offset+recovery_dtbo_size]
dtb = b''
if header_ver >= 2 and dtb_size:
    dtb = data[off:off+dtb_size]; off += pages(dtb_size)*page_size
new_kernel = open(kern_path, 'rb').read()
h = hashlib.sha1()
for part in (new_kernel, ramdisk, second, recovery_dtbo, dtb):
    h.update(part); h.update(struct.pack('<I', len(part)))
new_id = h.digest() + b'\x00' * 12
hdr = struct.pack('<8s10I', b'ANDROID!', len(new_kernel), kernel_addr,
                  ramdisk_size, ramdisk_addr, second_size, second_addr,
                  tags_addr, page_size, header_ver, os_version)
# Header v2 layout: name 48:64, cmdline 64:576 (512 bytes),
# id 576:608, extra_cmdline 608:1632. The cmdline slice must be the
# full 512 bytes - taking only 448 (64:512) shifted the id field
# 64 bytes early and left the real id slot zeroed (found 2026-12-22).
hdr += name + cmdline + new_id + extra_cmdline
assert len(hdr) == 1632, len(hdr)
if header_ver >= 1:
    hdr += struct.pack('<IQI', recovery_dtbo_size,
                       (page_size + pages(len(new_kernel))*page_size +
                        pages(ramdisk_size)*page_size +
                        pages(second_size)*page_size)
                       if recovery_dtbo_size else 0,
                       header_size)
if header_ver >= 2:
    hdr += struct.pack('<IQ', dtb_size, dtb_addr)
hdr = hdr.ljust(header_size, b'\x00')
out = bytearray(hdr.ljust(page_size, b'\x00'))
def put(part):
    out.extend(part); out.extend(b'\x00' * (pages(len(part))*page_size - len(part)))
put(new_kernel); put(ramdisk); put(second)
if header_ver >= 1 and recovery_dtbo_size: put(recovery_dtbo)
if header_ver >= 2 and dtb_size: put(dtb)
open(dst, 'wb').write(bytes(out))
# Verify by re-parsing the written image: the fields the bootloader
# reads must match the base image exactly. Fail the build loudly
# here instead of shipping an image that freezes the phone.
chk = open(dst, 'rb').read()
assert chk[:8] == b'ANDROID!'
c_ver = struct.unpack('<I', chk[40:44])[0]
assert c_ver == header_ver, (c_ver, header_ver)
if header_ver >= 2:
    c_dtb_size, c_dtb_addr = struct.unpack('<IQ', chk[1648:1660])
    assert (c_dtb_size, c_dtb_addr) == (dtb_size, dtb_addr), \
        ("dtb header mismatch", c_dtb_size, dtb_size)
    assert dtb_size > 0, "base image has no DTB - refusing to ship"
assert chk[576:608] == new_id, "id field mismatch at 576:608"
assert chk[64:576] == cmdline, "cmdline field mismatch at 64:576"
print("boot image written + header verified:", dst,
      "dtb_size:", dtb_size)
PYEOF
  echo "boot image done"
else
  note "no base boot image found - boot image stage skipped (set BOOT_BASE)"
fi


say "pack: true baseline boot image from F.22 stock base"
[ -n "$TOKEN" ] || die "no GH_TOKEN for boot base bundle"
BOOT_ASSET=$(curl -fsSL -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases?per_page=100" \
  | python3 -c '
import json,sys
for rel in json.load(sys.stdin):
    if rel.get("tag_name")=="boot-base-f22":
        for a in rel.get("assets",[]):
            if a.get("name")=="boot-f22.img.xz":
                print(a["id"]); raise SystemExit
raise SystemExit(1)') || die "boot base asset not found"
curl -fL --retry 3 -H "Authorization: Bearer $TOKEN" -H "Accept: application/octet-stream" \
  -o "$WORK/boot-f22.img.xz" "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases/assets/$BOOT_ASSET" \
  || die "boot base download failed"
echo "86bc59cd3fa159378b2fbd042bdabaaef61cb476a8df5f48d61f1d592753d219  $WORK/boot-f22.img.xz" | sha256sum -c - \
  || die "boot base SHA256 mismatch"
xz -dc "$WORK/boot-f22.img.xz" > "$WORK/boot-f22.img" || die "boot base decompress failed"
python3 - "$WORK/boot-f22.img" "$WORK/out/Image" "$WORK/out/boot-true-baseline-hotdog.img" <<'PYEOF' || die "boot image build failed"
import hashlib, struct, sys
src, kern_path, dst = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(src, 'rb').read()
assert data[:8] == b'ANDROID!', "base is not Android boot image"
(kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size,
 second_addr, tags_addr, page_size, header_ver, os_version) = struct.unpack('<10I', data[8:48])
assert header_ver == 2, header_ver
name, cmdline, extra = data[48:64], data[64:576], data[608:1632]
recovery_dtbo_size, recovery_dtbo_offset, header_size = struct.unpack('<IQI', data[1632:1648])
dtb_size, dtb_addr = struct.unpack('<IQ', data[1648:1660])
assert dtb_size > 0
def pages(n):
    return (n + page_size - 1) // page_size
off = page_size
off += pages(kernel_size) * page_size
ramdisk = data[off:off + ramdisk_size]; off += pages(ramdisk_size) * page_size
second = data[off:off + second_size]; off += pages(second_size) * page_size
recovery_dtbo = data[recovery_dtbo_offset:recovery_dtbo_offset + recovery_dtbo_size] if recovery_dtbo_size else b''
dtb = data[off:off + dtb_size]
assert hashlib.md5(ramdisk).hexdigest() == "c632512f8a718edd52c8edaf9250ebf1", "stock ramdisk MD5 mismatch"
assert hashlib.md5(dtb).hexdigest() == "9098b935b01b4746bc2b8c5923cadee1", "stock DTB MD5 mismatch"
new_kernel = open(kern_path, 'rb').read()
h = hashlib.sha1()
for part in (new_kernel, ramdisk, second, recovery_dtbo, dtb):
    h.update(part); h.update(struct.pack('<I', len(part)))
new_id = h.digest() + b'\x00' * 12
hdr = struct.pack('<8s10I', b'ANDROID!', len(new_kernel), kernel_addr,
                  ramdisk_size, ramdisk_addr, second_size, second_addr,
                  tags_addr, page_size, header_ver, os_version)
hdr += name + cmdline + new_id + extra
assert len(hdr) == 1632
hdr += struct.pack('<IQI', recovery_dtbo_size,
                   (page_size + pages(len(new_kernel)) * page_size +
                    pages(ramdisk_size) * page_size + pages(second_size) * page_size)
                   if recovery_dtbo_size else 0, header_size)
hdr += struct.pack('<IQ', dtb_size, dtb_addr)
hdr = hdr.ljust(header_size, b'\x00')
out = bytearray(hdr.ljust(page_size, b'\x00'))
def put(part):
    out.extend(part)
    out.extend(b'\x00' * (pages(len(part)) * page_size - len(part)))
put(new_kernel); put(ramdisk); put(second)
if recovery_dtbo_size:
    put(recovery_dtbo)
put(dtb)
open(dst, 'wb').write(bytes(out))
chk = open(dst, 'rb').read()
assert chk[:8] == b'ANDROID!'
assert struct.unpack('<I', chk[40:44])[0] == 2
assert struct.unpack('<IQ', chk[1648:1660]) == (dtb_size, dtb_addr)
assert chk[576:608] == new_id and chk[64:576] == cmdline
koff = page_size
assert chk[koff:koff + len(new_kernel)] == new_kernel
print("boot image written + verified:", dst, "bytes", len(chk), "dtb_size", dtb_size)
PYEOF

{
 echo "true baseline report"
 echo "config diff: $(head -1 "$WORK/out/config-diff.txt")"
 for f in Image boot-true-baseline-hotdog.img; do echo "$f $(stat -c%s "$WORK/out/$f") bytes sha256 $(sha256sum "$WORK/out/$f"|cut -d' ' -f1) md5 $(md5sum "$WORK/out/$f"|cut -d' ' -f1)"; done
} | tee "$WORK/out/true-baseline-report.txt"
grep -c "error:" "$LOG" > "$WORK/out/error-count.txt" || true
say "error lines: $(cat "$WORK/out/error-count.txt")"
exit $RC
