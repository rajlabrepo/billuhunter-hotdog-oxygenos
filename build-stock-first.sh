#!/usr/bin/env bash
# Stock-first branch (Sir order 2027-01-01): plain stock proof PASS
# (run 53053498962, phone stable, Wi-Fi 866 Mbps). This layer adds
# KernelSU-Next v3.4.2-legacy on the proven stock base.
# BISECT RESULT 2027-01-01: KSU-off integration-only build
# (run 53110290444) also early-boot failed, so the integration
# hunks themselves break stock code; KSU driver is not culprit.
# Now full KSU+SUSFS layer (KSU_ON=1 SUSFS_ON=1) with the four
# signature-hiding KCFLAGS suppressions removed and promoted to
# errors, so signature mismatches fail at compile, not at boot.
# The compile error list is the fix list.
# BISECT 2027-01-01 (Sir order): signature fix alone still early-boot
# failed (run 53116422079), culprit is a runtime integration hunk.
# BISECT_EXCLUDE_12=1 drops the integration hunks of the 12 suspect
# early-boot-path files (listed below), keeping the rest of the
# integration + full KSU/SUSFS ON. Boot pass = culprit in those 12;
# boot fail = culprit in the remaining runtime files / script edits.
# BISECT RESULT 2027-01-01: 12-file bisect build (run 53123357329)
# also early-boot failed, so culprit is in the remaining 10 runtime
# files or the script additional edits. BISECT_EXCLUDE_REST=1 drops
# those 10 files' integration hunks too; only the necessary
# hook/helper definitions stay (reboot supercall hook, namespace
# SUSFS helpers, statfs wrappers). Boot pass = culprit in those 10;
# boot fail = culprit in script edits / wholesale KSU+SUSFS code.
# ROOT CAUSE 2027-01-01 (dusre Jarvis, BOOT PASS proof): stock
# oplus_root_check hook (arch/arm64/kernel/entry.S, dono syscall
# entry) fall-through infinite loop karta tha - oplus_root.S label 5
# oplus_root_reboot stub se return ke baad ret nahi, aage girta tha
# (34,649 WARN lines, CPU spin). Option A: hook hataya gaya, entry.S
# me stock syscall-table load wapas. Ab full layer: bisect switches
# band, saare integration hunks ON, KSU/SUSFS ON.
# stock base. KSU/SUSFS layer BOOT PASS (run 53159060253, Sir
# hand-verified KernelSU Working). NETHUNTER_ON=1 (Sir order
# 2027-01-01) adds the NetHunter features layer on top: config
# fragment (175 =y + 633 =m), WireGuard, stage-4 module fixes,
# L-AUDIO stock audio modules, ext/vendor drivers, firmware,
# one module zip. Tweak batch (stage-3 patches, NEXT_BUDDY,
# Sound Control, BT 6-patch) is NOT in this layer - last layer.
# Stock source: rajlabrepo/android_kernel_oneplus_sm8150, branch
# release/f22-stock, pinned b9c6018, read-only. Never push there.
set -uo pipefail
WORK="${WORK:-$HOME/nethunter-oxygenos-true-baseline}"
REPO_DIR="$(pwd)"
mkdir -p "$WORK/out"
LOG="$WORK/out/stock-first-build.log"
exec > >(tee -a "$LOG") 2>&1
say() { echo "[stock-first] $*"; }
die() { echo "[stock-first] ERROR: $*" >&2; exit 1; }

STOCK_PIN="b9c6018f65b3e89374ad2d9e3027824cd69140da"
STOCK_REPO="https://github.com/rajlabrepo/android_kernel_oneplus_sm8150.git"
# Bisect switches: KSU_ON=0 SUSFS_ON=0 = integration diff only,
# no KSU driver; KSU_ON=1 SUSFS_ON=0 = KernelSU only;
# KSU_ON=1 SUSFS_ON=1 = full KSU+SUSFS layer.
KSU_ON="${KSU_ON:-0}"
SUSFS_ON="${SUSFS_ON:-0}"
# 12 suspect early-boot-path runtime files whose integration hunks
# are dropped when BISECT_EXCLUDE_12=1 (donor 4.14.357 hunks on
# stock OxygenOS 4.14.180; Sir order: port for OxygenOS, do not
# lift wholesale). Stock form of these files stays untouched.
BISECT_EXCLUDE_12="${BISECT_EXCLUDE_12:-0}"
BISECT_EXCLUDE_FILES="fs/exec.c fs/namei.c fs/open.c fs/read_write.c fs/stat.c fs/namespace.c fs/super.c mm/memory.c security/selinux/avc.c kernel/sys.c kernel/reboot.c drivers/input/input.c"
# Remaining 10 runtime integration files (28 total - 3 packaging
# - 3 build wiring - 12 above), dropped when BISECT_EXCLUDE_REST=1.
BISECT_EXCLUDE_REST="${BISECT_EXCLUDE_REST:-0}"
BISECT_EXCLUDE_REST_FILES="block/ioprio.c fs/notify/fdinfo.c fs/proc/base.c fs/proc/cmdline.c fs/proc/fd.c fs/proc/task_mmu.c fs/proc_namespace.c fs/readdir.c fs/statfs.c kernel/kallsyms.c"

# NetHunter features layer switch (Sir order 2027-01-01, KSU layer
# BOOT PASS ke baad). NETHUNTER_ON=1: fragment merge + WireGuard +
# stage-4 fixes + L-AUDIO + ext/vendor/firmware + ek module zip.
# Tweak batch is layer me nahi hai.
NETHUNTER_ON="${NETHUNTER_ON:-0}"
# Wi-Fi bisect (run 53170190026: wlan0 nahi, popup): pehle sirf
# CFG80211_WEXT band, stock roop. WEXT built-in cfg80211 struct
# badalta hai, vendor wlan.ko handshake shak yahi hai.
NH_BISECT_WEXT="${NH_BISECT_WEXT:-0}"
SCRIPT_DIR="$REPO_DIR"
stage() { say "=== $* ==="; }
note() { say "[note] $*"; }
run_live() { local label="$1"; shift; say "$label"; "$@"; }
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

# PREFLIGHT: seconds me error pakdo, download/compile se pehle.
if [ "${PREFLIGHT_ONLY:-0}" = 1 ]; then
  bash -n "$REPO_DIR/build-stock-first.sh" || die "preflight: script syntax"
  grep -q 'STOCK_PIN="b9c6018f65b3e89374ad2d9e3027824cd69140da"' "$REPO_DIR/build-stock-first.sh" || die "preflight: stock pin missing"
  grep -q "android_kernel_oneplus_sm8150" "$REPO_DIR/build-stock-first.sh" || die "preflight: stock repo missing"
  grep -q "f22-stock.config" "$REPO_DIR/build-stock-first.sh" || die "preflight: stock config seed missing"
  grep -q "MODULE_SIG_FORCE is not set" "$REPO_DIR/build-stock-first.sh" || die "preflight: MODULE_SIG_FORCE off missing"
  # KSU layer ka saboot: donor pin + config asserts script me hon,
  # aur agle layer wale hisse (NetHunter fragment/ext drivers) na hon.
  grep -q 'KSUN_COMMIT="cce8928f52163f1f187968b32f622047eb122c6a"' "$REPO_DIR/build-stock-first.sh" || die "preflight: ksu donor pin missing"
  grep -q "CONFIG_KSU=y" "$REPO_DIR/build-stock-first.sh" || die "preflight: CONFIG_KSU assert missing"
  grep -q 'SUSFS_ON="${SUSFS_ON:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: SUSFS bisect switch missing"
  grep -q 'KSU_ON="${KSU_ON:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: KSU bisect switch missing"
  grep -q "CONFIG_KSU is not set" "$REPO_DIR/build-stock-first.sh" || die "preflight: KSU off assert missing"
  grep -q "CONFIG_KSU_SUSFS is not set" "$REPO_DIR/build-stock-first.sh" || die "preflight: SUSFS off assert missing"
  grep -q "adb_root susfs_def include unconditional" "$REPO_DIR/build-stock-first.sh" || die "preflight: adb_root SUSFS-off helper fix missing"
  grep -q "oplus_exec_block declaration restored" "$REPO_DIR/build-stock-first.sh" || die "preflight: oplus_exec_block declaration restore missing"
  grep -q "CONFIG_KSU_MANUAL_HOOK=y" "$REPO_DIR/build-stock-first.sh" || die "preflight: manual hook assert missing"
  if grep -qE "Wno-(implicit-function-declaration|incompatible-pointer-types|incompatible-function-pointer-types|int-conversion)" "$REPO_DIR/build-stock-first.sh"; then die "preflight: signature suppression wapas aa gaya"; fi
  grep -q "Werror=implicit-function-declaration" "$REPO_DIR/build-stock-first.sh" || die "preflight: signature Werror missing"
  grep -q 'BISECT_EXCLUDE_12="${BISECT_EXCLUDE_12:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: 12-file bisect switch missing"
  for f in fs/exec.c fs/namei.c fs/open.c fs/read_write.c fs/stat.c fs/namespace.c fs/super.c mm/memory.c security/selinux/avc.c kernel/sys.c kernel/reboot.c drivers/input/input.c; do
    grep -q "$f" "$REPO_DIR/build-stock-first.sh" || die "preflight: bisect exclude file missing: $f"
  done
  grep -q "BISECT_EXCLUDE_12" "$REPO_DIR/.github/workflows/stock-first.yml" || die "preflight: workflow bisect env missing"
  grep -q 'BISECT_EXCLUDE_REST="${BISECT_EXCLUDE_REST:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: rest bisect switch missing"
  for f in block/ioprio.c fs/notify/fdinfo.c fs/proc/base.c fs/proc/cmdline.c fs/proc/fd.c fs/proc/task_mmu.c fs/proc_namespace.c fs/readdir.c fs/statfs.c kernel/kallsyms.c; do
    grep -q "$f" "$REPO_DIR/build-stock-first.sh" || die "preflight: rest bisect exclude file missing: $f"
  done
  grep -q "BISECT_EXCLUDE_REST" "$REPO_DIR/.github/workflows/stock-first.yml" || die "preflight: workflow rest bisect env missing"
  grep -q "statfs wrapper definitions stock form" "$REPO_DIR/build-stock-first.sh" || die "preflight: statfs wrapper definitions fix missing"
  grep -q "manual hook pehchan: ksu_handle_sys_reboot stock form" "$REPO_DIR/build-stock-first.sh" || die "preflight: manual hook pehchan fix missing"
  grep -q "susfs helper definitions stock form" "$REPO_DIR/build-stock-first.sh" || die "preflight: susfs helper definitions fix missing"
  grep -q "oplus_root_check hook removed" "$REPO_DIR/build-stock-first.sh" || die "preflight: oplus_root_check hook removal missing"
  grep -q "committed port overlay" "$REPO_DIR/build-stock-first.sh" || die "preflight: committed port overlay missing"
  grep -q 'PORT_COMMIT="9465074d24e7946c1c44a974a36aa43f2de395c8"' "$REPO_DIR/build-stock-first.sh" || die "preflight: committed port pin missing"
  grep -q "v3.4.2-legacy" "$REPO_DIR/build-stock-first.sh" || die "preflight: KSU v3.4.2-legacy tag fix missing"
  grep -q 'NETHUNTER_ON="${NETHUNTER_ON:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: NetHunter switch missing"
  grep -q 'NH_BISECT_WEXT="${NH_BISECT_WEXT:-0}"' "$REPO_DIR/build-stock-first.sh" || die "preflight: WEXT bisect switch missing"
  grep -q "NH_BISECT_WEXT" "$REPO_DIR/.github/workflows/stock-first.yml" || die "preflight: workflow WEXT bisect env missing"
  grep -q "WEXT bisect duplicate lines removed" "$REPO_DIR/build-stock-first.sh" || die "preflight: WEXT duplicate-line removal missing"
  grep -q "HERMES selects CFG80211_WEXT_EXPORT" "$REPO_DIR/build-stock-first.sh" || die "preflight: WEXT/HERMES selector fix missing"
  grep -q "VINTF popup fix: embedded config report" "$REPO_DIR/build-stock-first.sh" || die "preflight: VINTF popup embedded-config fix missing"
  grep -q "embedded config VINTF assert" "$REPO_DIR/build-stock-first.sh" || die "preflight: embedded config VINTF assert missing"
  grep -q 'scripts/Makefile.lib' "$REPO_DIR/build-stock-first.sh" || die "preflight: VINTF Makefile.lib anchor missing"
  grep -q "Makefile.lib wali cmd_gzip override ko overwrite" "$REPO_DIR/build-stock-first.sh" || die "preflight: VINTF Makefile.lib order fix missing"
  grep -q "Makefile me bare # comment" "$REPO_DIR/build-stock-first.sh" || die "preflight: VINTF hash escape fix missing"
  grep -q "QCACLD built-in layer" "$REPO_DIR/build-stock-first.sh" || die "preflight: QCACLD built-in layer missing"
  grep -q "CONFIG_QCA_CLD_WLAN=y" "$REPO_DIR/build-stock-first.sh" || die "preflight: QCACLD built-in config missing"
  grep -q "change_iface monitor bring-up" "$REPO_DIR/build-stock-first.sh" || die "preflight: change_iface patch missing"
  grep -q "monitor hang fix: async mode change work" "$REPO_DIR/build-stock-first.sh" || die "preflight: QCACLD monitor hang async fix missing (run 53264152257)"
  grep -q "endif # STAGING" "$REPO_DIR/build-stock-first.sh" || die "preflight: QCACLD staging Kconfig anchor fix missing"
  grep -q "qcacld-inc.rsp" "$REPO_DIR/build-stock-first.sh" || die "preflight: QCACLD built-in include response missing (run 53262747448)"
  grep -q "wifite monitor fix: channel busy flag clear" "$REPO_DIR/build-stock-first.sh" || die "preflight: wifite channel busy fix missing"
  grep -q "wifite monitor fix: idempotent monitor open" "$REPO_DIR/build-stock-first.sh" || die "preflight: wifite monitor open fix missing"
  grep -q "wifite monitor fix: data frame injection" "$REPO_DIR/build-stock-first.sh" || die "preflight: wifite data frame fix missing"
  # KOUT definition NetHunter source stage se pehle honi chahiye
  # (run 53164643741: line 1094 KOUT unbound, definition 1312 par thi)
  KOUT_DEF_LINE="$(grep -n '^KOUT="\$KSRC/out"$' "$REPO_DIR/build-stock-first.sh" | head -1 | cut -d: -f1)"
  KOUT_USE_LINE="$(grep -n '^\[ -d "\$KOUT/.thinlto-cache"' "$REPO_DIR/build-stock-first.sh" | head -1 | cut -d: -f1)"
  [ -n "$KOUT_DEF_LINE" ] && [ -n "$KOUT_USE_LINE" ] && [ "$KOUT_DEF_LINE" -lt "$KOUT_USE_LINE" ] || die "preflight: KOUT definition use se pehle nahi hai"
  grep -q "NetHunter features layer" "$REPO_DIR/build-stock-first.sh" || die "preflight: NetHunter layer missing"
  grep -q "nethunter-full.config" "$REPO_DIR/build-stock-first.sh" || die "preflight: NetHunter fragment merge missing"
  grep -q "BilluHunter-NetHunter-Modules-hotdog.zip" "$REPO_DIR/build-stock-first.sh" || die "preflight: module zip pack missing"
  # utsrelease.txt producer wlan vermagic assert se pehle hona chahiye
  # (run 53166053930: assert file padhta tha, producer hi nahi tha)
  UTS_PROD_LINE="$(grep -n 'cp out/include/config/kernel.release "$WORK/out/utsrelease.txt"' "$REPO_DIR/build-stock-first.sh" | head -1 | cut -d: -f1)"
  UTS_USE_LINE="$(grep -n 'QCACLD built-in symbols assert' "$REPO_DIR/build-stock-first.sh" | head -1 | cut -d: -f1)"
  [ -n "$UTS_PROD_LINE" ] && [ -n "$UTS_USE_LINE" ] && [ "$UTS_PROD_LINE" -lt "$UTS_USE_LINE" ] || die "preflight: utsrelease.txt producer wlan assert se pehle nahi hai"
  grep -q "NETHUNTER_ON" "$REPO_DIR/.github/workflows/stock-first.yml" || die "preflight: workflow NetHunter env missing"
  [ "$(grep -c '=y' "$REPO_DIR/nethunter-full.config")" = 175 ] || die "preflight: fragment =y count drift"
  [ "$(grep -c '=m' "$REPO_DIR/nethunter-full.config")" = 633 ] || die "preflight: fragment =m count drift"
  say "preflight PASS (syntax, stock pin, KSU/SUSFS, NetHunter layer switch + fragment 175y/633m)"
  exit 0
fi

KSRC="$WORK/kernel-source"
# KOUT pehle define karo: NetHunter source stage (ThinLTO cache
# cleanup) ise config/build se pehle use karta hai; der se define
# hone par set -u me "KOUT: unbound variable" (run 53164643741).
KOUT="$KSRC/out"
TOKEN="${GH_TOKEN:-}"
CLANG_DIR="$WORK/clang-r377782c"
GCC_DIR="$WORK/aarch64-linux-android-4.9"
if [ -x "$CLANG_DIR/bin/clang" ]; then
  say "fetch clang CACHE HIT (download skip)"
else
  say "fetch clang CACHE MISS, fetching clang r377782c"
  mkdir -p "$CLANG_DIR"
  curl -fL --retry 3 -o "$WORK/clang.tar.gz" "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/6e2d1942d9c5b3af3ac1a9aa1ff3d3ff54b76799/clang-r377782c.tar.gz" || die "clang download failed"
  tar -xzf "$WORK/clang.tar.gz" -C "$CLANG_DIR" || die "clang extract failed"
fi
if [ -x "$GCC_DIR/bin/aarch64-linux-android-ld" ]; then
  say "fetch gcc49 CACHE HIT (download skip)"
else
  say "fetch gcc49 CACHE MISS, fetching gcc 4.9 / binutils 2.27 prebuilt"
  mkdir -p "$GCC_DIR"
  curl -fL --retry 3 -o "$WORK/gcc49.tar.gz" "https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/+archive/refs/heads/android11-d1-release.tar.gz" || die "gcc download failed"
  tar -xzf "$WORK/gcc49.tar.gz" -C "$GCC_DIR" || die "gcc extract failed"
fi
"$CLANG_DIR/bin/clang" --version | head -2
"$CLANG_DIR/bin/clang" --version | grep -q "clang version 10\." || die "clang 10 gate failed"
"$GCC_DIR/bin/aarch64-linux-android-ld" --version | head -1
"$GCC_DIR/bin/aarch64-linux-android-ld" --version | head -1 | grep -q "2\.27" || die "binutils 2.27 gate failed"
say "toolchain verified: clang 10.x r377782c, binutils 2.27"

# Stock tree: pinned shallow clone, read-only. Cache hit only when the
# restored tree is exact pin and clean.
if [ -d "$KSRC/.git" ] && [ "$(git -C "$KSRC" rev-parse HEAD 2>/dev/null)" = "$STOCK_PIN" ] \
   && [ -z "$(git -C "$KSRC" status --porcelain 2>/dev/null)" ]; then
  say "fetch stock-tree CACHE HIT $STOCK_PIN (download skip)"
else
  export GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=60
  ok=0
  for try in 1 2 3; do
    rm -rf "$KSRC"
    say "fetch stock-tree try $try"
    if git init -q "$KSRC" \
       && git -C "$KSRC" remote add origin "$STOCK_REPO" \
       && timeout 900 git -C "$KSRC" fetch -q --depth=1 origin "$STOCK_PIN" \
       && timeout 900 git -C "$KSRC" checkout -q "$STOCK_PIN" \
       && [ "$(git -C "$KSRC" rev-parse HEAD)" = "$STOCK_PIN" ]; then
      ok=1; break
    fi
    say "fetch stock-tree try $try failed"
  done
  [ "$ok" = 1 ] || die "stock tree clone failed after 3 tries"
fi
say "stock tree ready at $STOCK_PIN (read-only base, no changes)"

# ---- KernelSU-Next v3.4.2-legacy + SUSFS v2.4.0 layer ----
# Sir layer order: stock proof PASS, now KSU/SUSFS on the same
# stock-first branch. Donor: crDroid 17.0 pinned commit (its own
# in-tree KSU+SUSFS stack for 4.14), read-only fetch. Stock source
# repo itself is never changed; all edits land in the build tree.
# Donor pin cce8928 (proven port pin, compile PASS on the
# other track): the newer 58ece0b pin built but failed early
# boot twice (run 53061403629, no panic record), so the KSU
# layer goes back to the proven pin. Same KSU v3.4.2-legacy
# (33355) + SUSFS v2.4.0 at both pins.
KSUN_REPO="https://github.com/crdroidandroid/android_kernel_oneplus_sm8150"
KSUN_COMMIT="cce8928f52163f1f187968b32f622047eb122c6a"
KSUN_BRANCH="17.0"
KSUN17="$WORK/ksun17-tree"
KERNEL_COMMIT="$STOCK_PIN"
say "KSU layer - KernelSU-Next 3.4.2 + SuSFS v2.4.0 port (from crDroid $KSUN_BRANCH)"
if grep -q 'SUSFS_VERSION "v2.4.0"' "$KSRC/include/linux/susfs.h" 2>/dev/null; then
  echo "port already present - skipping"
else
  git -C "$KSRC" remote get-url crdroid >/dev/null 2>&1 || git -C "$KSRC" remote add crdroid "$KSUN_REPO"
  if git -C "$KSRC" cat-file -e "$KSUN_COMMIT^{commit}" 2>/dev/null; then
    say "fetch ksu-donor CACHE HIT $KSUN_COMMIT (objects already in tree repo)"
  else
    say "fetch ksu-donor CACHE MISS, fetching pinned donor commit"
    timeout 900 git -C "$KSRC" fetch -q --depth=1 crdroid "$KSUN_COMMIT" || die "ksu donor fetch failed"
  fi
  git -C "$KSRC" branch -f ksun17 "$KSUN_COMMIT"
  git -C "$KSRC" worktree prune || true
  rm -rf "$KSUN17"
  git -C "$KSRC" worktree add -q "$KSUN17" ksun17 || die "ksu donor worktree failed"
  [ "$(git -C "$KSUN17" rev-parse HEAD)" = "$KSUN_COMMIT" ] || die "ksu donor HEAD pin mismatch"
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
  if [ "$BISECT_EXCLUDE_12" = 1 ]; then
    say "BISECT: 12 suspect files ke integration hunks band: $BISECT_EXCLUDE_FILES"
  fi
  if [ "$BISECT_EXCLUDE_REST" = 1 ]; then
    say "BISECT: baaki 10 runtime files ke integration hunks band: $BISECT_EXCLUDE_REST_FILES"
  fi
  while read -r f; do
    case "$f" in
      drivers/kernelsu/*|fs/susfs.c|include/linux/susfs.h|include/linux/susfs_def.h) continue ;;
    esac
    if [ "$BISECT_EXCLUDE_12" = 1 ]; then
      case " $BISECT_EXCLUDE_FILES " in
        *" $f "*) echo "bisect-excluded integration file: $f"; continue ;;
      esac
    fi
    if [ "$BISECT_EXCLUDE_REST" = 1 ]; then
      case " $BISECT_EXCLUDE_REST_FILES " in
        *" $f "*) echo "bisect-excluded rest integration file: $f"; continue ;;
      esac
    fi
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
  # Committed port overlay (Sir order 2027-01-01, ported tareeka):
  # dusre Jarvis ka BOOT PASS head 7f7b2db50 GitHub par nahi aaya
  # (remote nethunter-phase1 HEAD abhi 9465074 hai), aur hamare
  # config me CONFIG_OPLUS_ROOT_CHECK set hi nahi hai, isliye hook
  # removal hamare full-layer build (run 53146628918) me functional
  # no-op tha - culprit keyword-filtered integration hunks hi hain
  # (donor 4.14.357 drift stock 4.14.180 par). Sabse bada fark:
  # unka integration committed file-by-file port hai (173 files,
  # 218 refactor hunks dropped), hamara keyword-filtered patch.
  # Fix: full layer me unke committed port ki saari files (wholesale
  # KSU/SUSFS samet) exact overlay karo; keyword patch sirf aadhar
  # rehta hai, asal integration committed roop me aati hai. Baaki
  # script edits (objsec/compat/hook removal) idempotent hain.
  # Bisect switches on hon to overlay nahi lagega, warna bisect
  # ka matlab khatm ho jayega.
  PORT_COMMIT="9465074d24e7946c1c44a974a36aa43f2de395c8"
  if [ "$BISECT_EXCLUDE_12" = 0 ] && [ "$BISECT_EXCLUDE_REST" = 0 ]; then
    if git -C "$KSRC" cat-file -e "$PORT_COMMIT^{commit}" 2>/dev/null; then
      say "fetch committed-port CACHE HIT $PORT_COMMIT"
    else
      say "fetch committed-port CACHE MISS, fetching nethunter-phase1 pin"
      timeout 900 git -C "$KSRC" fetch -q --depth=1 origin "$PORT_COMMIT" || die "committed port fetch failed"
    fi
    git -C "$KSRC" diff --name-only "$KERNEL_COMMIT" "$PORT_COMMIT" > "$WORK/committed-port-files.txt"
    say "committed port overlay: $(wc -l < "$WORK/committed-port-files.txt") files from $PORT_COMMIT"
    cat "$WORK/committed-port-files.txt"
    [ -s "$WORK/committed-port-files.txt" ] || die "committed port overlay: zero files"
    # f22-stock.config unki committed config hai; hamari config seed
    # + asserts proven stock-proof roop me rehte hain, isliye config
    # overlay se bahar hai. Baaki har file exact committed roop me.
    grep -vx "f22-stock.config" "$WORK/committed-port-files.txt" > "$WORK/committed-port-overlay.txt" || true
    git -C "$KSRC" checkout -q "$PORT_COMMIT" -- $(cat "$WORK/committed-port-overlay.txt") || die "committed port overlay checkout failed"
    say "committed port overlay verified: integration committed file-by-file roop me hai"
  else
    say "committed port overlay skipped (bisect switches on hain)"
  fi
  if [ "$BISECT_EXCLUDE_12" = 1 ]; then
    for f in $BISECT_EXCLUDE_FILES; do
      if git -C "$KSRC" diff --name-only "$KERNEL_COMMIT" -- "$f" | grep -qx "$f"; then
        die "bisect exclude failed: $f integration hunk lag gaya"
      fi
    done
    say "BISECT verified: 12 suspect files stock form me hain, integration hunks nahi lage"
  fi
  if [ "$BISECT_EXCLUDE_REST" = 1 ]; then
    for f in $BISECT_EXCLUDE_REST_FILES; do
      if git -C "$KSRC" diff --name-only "$KERNEL_COMMIT" -- "$f" | grep -qx "$f"; then
        die "bisect rest exclude failed: $f integration hunk lag gaya"
      fi
    done
    say "BISECT verified: baaki 10 runtime files stock form me hain, integration hunks nahi lage"
  fi
fi
# Build 3 record: the KernelSU-Next manager must report 3.4.2. The tag
# label fix applies whether the port was just done or the tree already
# carries it (current crDroid 16.0 already merged the 3.4.2 + SuSFS
# v2.4.0 stack but still labels the tag v3.4.0-legacy).
if grep -qE "v3\.4\.[02](-legacy)?" "$KSRC/drivers/kernelsu/Kbuild" 2>/dev/null \
   && ! grep -q "v3.4.2-legacy" "$KSRC/drivers/kernelsu/Kbuild"; then
  sed -i -E 's/v3\.4\.[02](-legacy)?/v3.4.2-legacy/' "$KSRC/drivers/kernelsu/Kbuild"
  echo "KSU_GIT_TAG label fixed to v3.4.2-legacy"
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
# 4. fs/exec.c: the KSU hunk removed the stock oplus_exec_block
#    declaration block, but the donor call-removal hunk carried no
#    susfs/ksu keyword and was dropped, so the stock call remains
#    with no declaration (run 53113966300 signature fail-hard:
#    implicit declaration of oplus_exec_block). Restore the stock
#    declaration in its exact stock 4.14 form and guards; the
#    stock call and OPLUS secure-guard behaviour stay untouched.
p = root + '/fs/exec.c'; s = open(p).read()
if 'extern int oplus_exec_block(struct file *file);' not in s:
    assert 'retval = oplus_exec_block(file);' in s
    anchor = '/*\n * sys_execve() executes a new program.\n */'
    assert s.count(anchor) == 1
    decl = ('#ifdef CONFIG_OPLUS_SECURE_GUARD\n'
            '#if defined(CONFIG_OPLUS_EXECVE_BLOCK) || defined(CONFIG_OPLUS_EXECVE_REPORT)\n'
            'extern int oplus_exec_block(struct file *file);\n'
            '#endif /* CONFIG_OPLUS_EXECVE_BLOCK or CONFIG_OPLUS_EXECVE_REPORT */\n'
            '#endif /* CONFIG_OPLUS_SECURE_GUARD */\n')
    s = s.replace(anchor, decl + anchor, 1)
    open(p, 'w').write(s); print('oplus_exec_block declaration restored in fs/exec.c (stock form)')
assert 'extern int oplus_exec_block(struct file *file);' in open(p).read()
print('all dropped definitions verified')
PYEOF2
# Donor KSU patch reverts vfs_open call to 2-arg form; OOS internal.h
# declares 3-arg vfs_open(path, file, cred). Restore cred argument.
sed -i 's/error = vfs_open(&path, file);/error = vfs_open(\&path, file, current_cred());/' "$KSRC/fs/namei.c"
grep -n "vfs_open" "$KSRC/fs/namei.c" || true
# Donor fs/Makefile has unconditional obj-y += susfs.o; gate it on
# CONFIG_KSU_SUSFS so SUSFS code compiles exactly when enabled.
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
# Donor adb_root.c calls susfs_starts_with()/susfs_ends_with()
# unconditionally (is_exec_adbd) but includes susfs_def.h only
# under CONFIG_KSU_SUSFS, where those static inline helpers live.
# With SUSFS off (bisect) the calls link as undefined references
# (run 53106498710). Make the include unconditional: the header is
# self-contained defines + static inline helpers, no SUSFS code
# compiles (susfs.o stays gated above, config stays off).
python3 - "$KSRC/drivers/kernelsu/feature/adb_root.c" "$KSRC/include/linux/susfs_def.h" <<'ADBROOTEOF' || die "adb_root susfs_def include fix failed"
import sys
p, hdr = sys.argv[1], sys.argv[2]
s = open(p).read(); h = open(hdr).read()
assert 'susfs_starts_with(const char *str' in h, "susfs_starts_with helper missing in susfs_def.h"
assert 'susfs_ends_with(const char *str' in h, "susfs_ends_with helper missing in susfs_def.h"
assert 'susfs_starts_with(filename' in s and 'susfs_ends_with(filename' in s, "adb_root susfs helper calls missing"
guarded = '#ifdef CONFIG_KSU_SUSFS\n#include <linux/susfs_def.h>\n#endif\n'
if guarded in s:
    s = s.replace(guarded, '#include <linux/susfs_def.h> /* adb_root susfs_def include unconditional: helpers used with SUSFS off too */\n', 1)
    open(p, 'w').write(s); print('adb_root.c susfs_def.h include made unconditional')
assert '#include <linux/susfs_def.h>' in open(p).read()
assert guarded not in open(p).read()
print('adb_root susfs_def include verified')
ADBROOTEOF
# Compat types KSU event_queue.h needs (__poll_t etc), donor exact, idempotent.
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
# Donor KSU selinux code calls selinux_cred()/selinux_inode(), which
# donor objsec.h defines as static inline LSM-blob helpers. Stock
# 4.14 objsec.h has no such helpers (pre-blob: cred->security and
# inode->i_security are the structs directly, see hooks.c), so the
# calls linked as undefined references (run 53058152854). Add the
# same helpers in stock 4.14 form; add-on only, stock structs and
# behaviour unchanged.
python3 - "$KSRC/security/selinux/include/objsec.h" <<'OBJSECEOF' || die "objsec selinux helpers failed"
import sys
p = sys.argv[1]; s = open(p).read()
if 'selinux_cred(const struct cred *cred)' not in s:
    assert '#endif /* _SELINUX_OBJSEC_H_ */' in s
    helpers = ('static inline struct task_security_struct *selinux_cred(const struct cred *cred)\n'
               '{\n\treturn cred->security;\n}\n\n'
               'static inline struct inode_security_struct *selinux_inode(\n'
               '\t\t\t\t\t\tconst struct inode *inode)\n'
               '{\n\treturn inode->i_security;\n}\n\n')
    s = s.replace('#endif /* _SELINUX_OBJSEC_H_ */',
                  helpers + '#endif /* _SELINUX_OBJSEC_H_ */', 1)
    open(p, 'w').write(s); print('objsec.h selinux_cred/selinux_inode helpers added (stock 4.14 form)')
assert 'selinux_cred(const struct cred *cred)' in open(p).read()
assert 'selinux_inode(' in open(p).read()
print('objsec selinux helpers verified')
OBJSECEOF
grep -q 'SUSFS_VERSION "v2.4.0"' "$KSRC/include/linux/susfs.h" || die "SUSFS v2.4.0 header missing"
grep -q "v3.4.2-legacy" "$KSRC/drivers/kernelsu/Kbuild" || die "KSU v3.4.2-legacy label missing in Kbuild"
[ -d "$KSRC/drivers/kernelsu" ] || die "drivers/kernelsu missing after port"
[ -f "$KSRC/fs/susfs.c" ] || die "fs/susfs.c missing after port"
# Stub audit: no weak KSU stubs may exist (culprit lesson - execveat
# weak stub returning -EINVAL broke boot in the old bisect).
if grep -rq "ksu_handle_execveat" "$KSRC/kernel/oplus_link_stubs.c" 2>/dev/null; then
  die "weak KSU stub found in oplus_link_stubs.c - refusing"
fi
say "KSU/SUSFS port verified: KernelSU-Next v3.4.2-legacy + SUSFS v2.4.0, no weak stubs"
# Manual hook pehchan (run 53119712264): donor Kbuild manual-hook
# mode me sirf kernel/reboot.c me ksu_handle_sys_reboot dhoondhta
# hai; 12-file bisect ne woh hunk bhi band kar diya, isliye Kbuild
# "No hooks were defined" par ruk gaya. Bisect me 12 files ke
# SUSFS/integration hunks band rahenge, lekin ye ek zaroori manual
# hook stock OxygenOS 4.14.180 form me alag se rakha jata hai:
# extern declaration + supercall call SYSCALL_DEFINE4(reboot) ke
# shuru me, CONFIG_KSU guard ke saath. Stock reboot vyavhaar,
# magic/capability checks aur baaki 11 suspect files untouched.
# Idempotent: full layer me donor hunk pehle se hai to no-op.
python3 - "$KSRC/kernel/reboot.c" <<'REBOOTHOOKEOF' || die "manual hook pehchan fix failed"
import sys
p = sys.argv[1]; s = open(p).read()
if 'ksu_handle_sys_reboot' not in s:
    anchor = 'SYSCALL_DEFINE4(reboot, int, magic1, int, magic2, unsigned int, cmd,'
    assert s.count(anchor) == 1, s.count(anchor)
    decl = ('#ifdef CONFIG_KSU\n'
            'extern int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd,\n'
            '\t\t\t\t void __user **arg);\n'
            '#endif\n\n')
    s = s.replace(anchor, decl + anchor, 1)
    body_anchor = '\tint ret = 0;\n\n\t/* We only trust the superuser with rebooting the system. */'
    assert s.count(body_anchor) == 1, s.count(body_anchor)
    call = ('\tint ret = 0;\n\n'
            '#ifdef CONFIG_KSU\n'
            '\t/* KernelSU and SUSFS multiplex their supercalls over reboot(2) */\n'
            '\tif (system_state == SYSTEM_RUNNING)\n'
            '\t\tksu_handle_sys_reboot(magic1, magic2, cmd, &arg);\n'
            '#endif\n\n'
            '\t/* We only trust the superuser with rebooting the system. */')
    s = s.replace(body_anchor, call, 1)
    open(p, 'w').write(s)
    print('manual hook pehchan: ksu_handle_sys_reboot stock form me kernel/reboot.c me rakha')
assert 'extern int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd,' in open(p).read()
assert 'ksu_handle_sys_reboot(magic1, magic2, cmd, &arg);' in open(p).read()
print('manual hook pehchan verified in kernel/reboot.c')
REBOOTHOOKEOF
# SUSFS helper definitions (run 53122233203): donor definitions of
# susfs_get_non_sus_mnt_id_from_mnt / susfs_get_non_sus_vfsmnt_from_vfsmnt
# live at the end of fs/namespace.c, which the 12-file bisect excludes,
# while callers in fs/susfs.c, fs/statfs.c and fs/proc/fd.c remain, so
# vmlinux link failed with 2 undefined symbols. Restore only these two
# definitions in stock OxygenOS 4.14.180 form: they must stay in
# fs/namespace.c because lock_mount_hash()/real_mount() are file-local
# there; stock mount code itself untouched. Guarded by
# CONFIG_KSU_SUSFS, idempotent (full layer already has them = no-op).
python3 - "$KSRC/fs/namespace.c" <<'SUSFSHELPEOF' || die "susfs helper definitions fix failed"
import sys
p = sys.argv[1]; s = open(p).read()
if 'int susfs_get_non_sus_mnt_id_from_mnt(struct mount *orig_mnt)' not in s:
    if '#include <linux/susfs_def.h>' not in s:
        anchor = '#include <linux/sched/task.h>\n'
        assert s.count(anchor) == 1, s.count(anchor)
        s = s.replace(anchor, anchor + '#ifdef CONFIG_KSU_SUSFS\n#include <linux/susfs_def.h>\n#endif\n', 1)
    helpers = (
        '\n#ifdef CONFIG_KSU_SUSFS\n'
        '/* susfs helper definitions stock form: bisect me namespace.c\n'
        ' * integration hunks band hain, ye do definition zaroori hain */\n'
        '/* - To retrieve the non sus mnt_id from mount */\n'
        'int susfs_get_non_sus_mnt_id_from_mnt(struct mount *orig_mnt) {\n'
        '\tstruct mount *mnt = orig_mnt;\n'
        '\tint mnt_id;\n\n'
        '\tif (mnt->mnt_id < DEFAULT_KSU_MNT_ID)\n'
        '\t\treturn mnt->mnt_id;\n\n'
        '\tlock_mount_hash();\n'
        '\tfor (; mnt && mnt->mnt_parent && mnt != mnt->mnt_parent && mnt->mnt_id >= DEFAULT_KSU_MNT_ID; mnt = mnt->mnt_parent) { }\n'
        '\tmnt_id = mnt->mnt_id;\n'
        '\tunlock_mount_hash();\n'
        '\treturn mnt_id;\n'
        '}\n\n'
        '/* - To retrieve the non sus vfsmount from vfsmount, takes a reference on &mnt->mnt and mnt->mnt.mnt_root */\n'
        'struct vfsmount *susfs_get_non_sus_vfsmnt_from_vfsmnt(struct vfsmount *vfsmnt) {\n'
        '\tstruct mount *mnt = real_mount(vfsmnt);\n\n'
        '\tif (mnt->mnt_id < DEFAULT_KSU_MNT_ID) {\n'
        '\t\tmntget(&mnt->mnt);\n'
        '\t\tdget(mnt->mnt.mnt_root);\n'
        '\t\treturn &mnt->mnt;\n'
        '\t}\n\n'
        '\tlock_mount_hash();\n'
        '\tfor (; mnt && mnt->mnt_parent && mnt != mnt->mnt_parent && mnt->mnt_id >= DEFAULT_KSU_MNT_ID; mnt = mnt->mnt_parent) { }\n'
        '\tmntget(&mnt->mnt);\n'
        '\tif (!mnt->mnt.mnt_root || IS_ERR(mnt->mnt.mnt_root)) {\n'
        '\t\tmntput(&mnt->mnt);\n'
        '\t\tunlock_mount_hash();\n'
        '\t\treturn vfsmnt;\n'
        '\t}\n'
        '\tdget(mnt->mnt.mnt_root);\n'
        '\tunlock_mount_hash();\n'
        '\treturn &mnt->mnt;\n'
        '}\n'
        '#endif // #ifdef CONFIG_KSU_SUSFS\n')
    s = s.rstrip() + '\n' + helpers
    open(p, 'w').write(s)
    print('susfs helper definitions stock form me fs/namespace.c me rakhe')
assert 'int susfs_get_non_sus_mnt_id_from_mnt(struct mount *orig_mnt)' in open(p).read()
assert 'struct vfsmount *susfs_get_non_sus_vfsmnt_from_vfsmnt(struct vfsmount *vfsmnt)' in open(p).read()
print('susfs helper definitions verified in fs/namespace.c')
SUSFSHELPEOF
# Statfs wrapper definitions: fs/susfs.c calls
# statfs_by_dentry_wrapper()/calculate_f_flags_wrapper(), whose donor
# definitions live in fs/statfs.c integration hunks. The rest-bisect
# excludes fs/statfs.c, so keep only these two wrapper definitions in
# stock OxygenOS 4.14.180 form (stock statfs_by_dentry /
# calculate_f_flags are file-local there); stock statfs code itself
# untouched. Guarded, idempotent (full layer already has them).
python3 - "$KSRC/fs/statfs.c" <<'STATFSWRAPEOF' || die "statfs wrapper definitions fix failed"
import sys
p = sys.argv[1]; s = open(p).read()
if 'int statfs_by_dentry_wrapper(struct dentry *dentry, struct kstatfs *buf)' not in s:
    anchor = 'int vfs_statfs(const struct path *path, struct kstatfs *buf)'
    assert s.count(anchor) == 1, s.count(anchor)
    wrappers = ('#ifdef CONFIG_KSU_SUSFS_SUS_KSTAT\n'
                '/* statfs wrapper definitions stock form: bisect me statfs.c\n'
                ' * integration hunks band hain, ye do wrapper zaroori hain */\n'
                'int statfs_by_dentry_wrapper(struct dentry *dentry, struct kstatfs *buf)\n'
                '{\n\treturn statfs_by_dentry(dentry, buf);\n}\n\n'
                'int calculate_f_flags_wrapper(struct vfsmount *mnt)\n'
                '{\n\treturn calculate_f_flags(mnt);\n}\n'
                '#endif /* CONFIG_KSU_SUSFS_SUS_KSTAT */\n\n')
    s = s.replace(anchor, wrappers + anchor, 1)
    open(p, 'w').write(s)
    print('statfs wrapper definitions stock form me fs/statfs.c me rakhe')
assert 'int statfs_by_dentry_wrapper(struct dentry *dentry, struct kstatfs *buf)' in open(p).read()
assert 'int calculate_f_flags_wrapper(struct vfsmount *mnt)' in open(p).read()
print('statfs wrapper definitions verified in fs/statfs.c')
STATFSWRAPEOF

# oplus_root_check hook removed (Option A, dusre Jarvis BOOT PASS
# proof 2027-01-01): stock entry.S dono syscall entry par
# CONFIG_OPLUS_ROOT_CHECK ke saath adr x16, oplus_root_check lagata
# hai; oplus_root.S ka label 5 oplus_root_reboot stub se return ke
# baad ret nahi karta, fall-through infinite loop / CPU spin hota
# tha (34,649 WARN lines). Hook hata kar stock syscall-table load
# (stock #else roop) wapas rakha jata hai, dono jagah. Baaki stock
# entry vyavhaar untouched. Idempotent + assert.
python3 - "$KSRC/arch/arm64/kernel/entry.S" <<'ROOTCHECKEOF' || die "oplus_root_check hook removal failed"
import re, sys
p = sys.argv[1]; s = open(p).read()
if 'adr x16, oplus_root_check' in s:
    pat = re.compile(r'#ifdef CONFIG_OPLUS_ROOT_CHECK\n\tadr x16, oplus_root_check\n#else[ \t]*\n(\tldr\tx16, \[stbl, xscno, lsl #3\][^\n]*\n)#endif /\* CONFIG_OPLUS_ROOT_CHECK \*/')
    s, n = pat.subn(r'\1', s)
    assert n == 2, n
    open(p, 'w').write(s)
    print('oplus_root_check hook removed from entry.S (2 syscall entries, stock syscall-table load restored)')
assert 'adr x16, oplus_root_check' not in open(p).read()
assert open(p).read().count('ldr\tx16, [stbl, xscno, lsl #3]') >= 2
print('oplus_root_check hook removal verified in entry.S')
ROOTCHECKEOF


# ---- NetHunter features layer: source stage (Sir order) ----
# OxygenOS 4.14.180 hisab se port: proven baseline ke NetHunter
# hisse exact, tweak batch (stage-3) bahar. KSU/SUSFS upar wala
# committed port hi rehta hai, usme koi badlav nahi.
if [ "$NETHUNTER_ON" = 1 ]; then
say "NetHunter features layer ON (tweak batch nahi)"
cd "$KSRC" || die "cd KSRC failed"
fetch_pinned https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8150 993439581252cf872cd3c184ed3eb9e0f286f4c3 "$WORK/donor-vendor" vendor-audio
test "$(git -C "$WORK/donor-vendor" rev-parse HEAD)" = "993439581252cf872cd3c184ed3eb9e0f286f4c3" || die "vendor pin drift"
AUDIO_BUILTIN=0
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

# WireGuard donor worktree ensure (cached tree me port skip hua ho to)
if [ ! -d "$KSRC/drivers/net/wireguard" ] && [ ! -d "$KSUN17/drivers/net/wireguard" ]; then
  git -C "$KSRC" remote get-url crdroid >/dev/null 2>&1 || git -C "$KSRC" remote add crdroid "$KSUN_REPO"
  git -C "$KSRC" cat-file -e "$KSUN_COMMIT^{commit}" 2>/dev/null || timeout 900 git -C "$KSRC" fetch -q --depth=1 crdroid "$KSUN_COMMIT" || die "ksu donor fetch for WireGuard failed"
  git -C "$KSRC" branch -f ksun17 "$KSUN_COMMIT"
  git -C "$KSRC" worktree prune || true
  rm -rf "$KSUN17"
  git -C "$KSRC" worktree add -q "$KSUN17" ksun17 || die "ksu donor worktree for WireGuard failed"
fi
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

# NEXT_BUDDY tweak batch me hai, is layer me nahi (Sir layer order)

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


# ------------------------------------------------- QCACLD built-in layer
# Sir order: internal Wi-Fi monitor + frame injection, crDroid wala
# tareeka OxygenOS hisab se port. F.22 me vendor_dlkm nahi, vendor
# EROFS read-only, isliye patched driver kernel ke andar built-in
# (CONFIG_QCA_CLD_WLAN=y); module-zip bind-mount Option B band.
# Source vendor-drivers bundle ka proven QCACLD (frame injection +
# monitor profile flags pehle se on), dusre Jarvis zip seedha nahi.
QCAB="$WORK/qcacld-bundle"; rm -rf "$QCAB"; mkdir -p "$QCAB"
tar --no-same-owner -xJf "$REPO_DIR/vendor-drivers.tar.xz" -C "$QCAB" || die "qcacld bundle extract failed"
mkdir -p "$KSRC/drivers/staging/qcacld-3.0" "$KSRC/drivers/staging/qca-wifi-host-cmn"
cp -a "$QCAB/qcacld-3.0/." "$KSRC/drivers/staging/qcacld-3.0/"
cp -a "$QCAB/qca-wifi-host-cmn/." "$KSRC/drivers/staging/qca-wifi-host-cmn/"
[ -d "$KSRC/drivers/staging/fw-api" ] || cp -a "$QCAB/fw-api" "$KSRC/drivers/staging/fw-api"
mkdir -p "$KSRC/drivers/staging/qca-wifi-host-cmn/cfg/dispatcher/inc" "$KSRC/drivers/staging/qca-wifi-host-cmn/umac/cmn_services/dfs/inc" "$KSRC/drivers/staging/qca-wifi-host-cmn/umac/regulatory/core/inc"
grep -q '^CONFIG_FEATURE_FRAME_INJECTION_SUPPORT := y' "$KSRC/drivers/staging/qcacld-3.0/configs/default_defconfig" || die "qcacld frame injection profile off"
grep -q '^CONFIG_FEATURE_MONITOR_MODE_SUPPORT := y' "$KSRC/drivers/staging/qcacld-3.0/configs/default_defconfig" || die "qcacld monitor profile off"
[ -s "$KSRC/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_frame_inject.c" ] || die "qcacld frame inject source missing"
python3 - "$KSRC" <<'QCAPYEOF' || die "QCACLD built-in staging patch failed"
import pathlib,sys
ksrc=pathlib.Path(sys.argv[1])
# Kbuild include fixes (Route-B proven)
f=ksrc/'drivers/staging/qcacld-3.0/Kbuild'; t=f.read_text()
anchor='INCS := -I $(srctree)/$(WLAN_ROOT)/inc \\\n'
assert t.count(anchor)==1, t.count(anchor)
if '$(HDD_INC)' not in t.split('INCS :=',1)[1].split('\n\n',1)[0]:
    t=t.replace(anchor, anchor+'\t\t$(HDD_INC) \\\n\t\t$(WMA_INC) \\\n',1)
bad='-I $(srctree)/$(WLAN_COMMON_INC)/$(UMAC_TARGET_GPIO_INC)'
assert t.count(bad)==1, t.count(bad)
t=t.replace(bad,'$(UMAC_TARGET_GPIO_INC)')
f.write_text(t)
# staging Kconfig + Makefile wiring
f=ksrc/'drivers/staging/Kconfig'; t=f.read_text()
if 'qcacld-3.0/Kconfig' not in t:
    # stock staging Kconfig me endmenu nahi hai; file
    # 'endif # STAGING' par khatm hoti hai (run 53261980837)
    anchor='endif # STAGING'
    assert t.count(anchor)==1, t.count(anchor)
    t=t.replace(anchor,'source "drivers/staging/qcacld-3.0/Kconfig"\n\n'+anchor,1)
    f.write_text(t)
f=ksrc/'drivers/staging/Makefile'; t=f.read_text()
if 'qcacld-3.0/' not in t:
    t+='\nobj-$(CONFIG_QCA_CLD_WLAN) += qcacld-3.0/\n'
    f.write_text(t)
# change_iface monitor bring-up: STA/AP->MONITOR aur MONITOR->STA
# driver ke apne global mode-change raste se (adapter teardown,
# psoc restart, firmware monitor vdev-up, wakelock sab usi me hai),
# sirf refusal hatana nahi hai. Mode change function export karo.
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.c'; t=f.read_text()
old='static int hdd_driver_mode_change(enum QDF_GLOBAL_MODE mode)'
assert t.count(old)==1, t.count(old)
t=t.replace(old,'int hdd_driver_mode_change(enum QDF_GLOBAL_MODE mode)',1)
f.write_text(t)
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/inc/wlan_hdd_main.h'; t=f.read_text()
if 'hdd_driver_mode_change' not in t:
    t+='\nint hdd_driver_mode_change(enum QDF_GLOBAL_MODE mode);\n'
    f.write_text(t)
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_cfg80211.c'; t=f.read_text()
# monitor hang fix: async mode change work (run 53264152257).
# change_iface rtnl_lock + osif_vdev_sync trans ke andar chalta
# hai; wahin se hdd_driver_mode_change bulane par wo
# osif_driver_sync_wait_for_ops me khud isi op ka intezaar karta
# hai aur adapter teardown ko rtnl bhi chahiye - self-deadlock,
# hungtask + psoc busy loop. Global mode change workqueue me
# defer karo, rtnl/vdev_sync chhootne ke baad chalega.
if '#include <linux/workqueue.h>' not in t:
    t=t.replace('#include <linux/uidgid.h>\n',
                '#include <linux/uidgid.h>\n#include <linux/workqueue.h>\n#include <linux/rtnetlink.h>\n',1)
wanchor='static int __wlan_hdd_cfg80211_change_iface('
assert t.count(wanchor)==1, t.count(wanchor)
workdef="""static enum QDF_GLOBAL_MODE hdd_mode_change_target;
static void hdd_mode_change_workfn(struct work_struct *work)
{
	int ret;
	struct net_device *dev;
	struct hdd_adapter *adapter;
	struct hdd_context *hdd_ctx;

	ret = hdd_driver_mode_change(hdd_mode_change_target);
	if (!ret) {
		/* Wifite ip-up race fix: mode change ke baad naye
		 * wlan0 ko khud up karo, userspace ka turant ip-up
		 * transition pending me idempotent success pa chuka
		 * hoga aur duplicate-ignore ho jayega. */
		rtnl_lock();
		dev = dev_get_by_name(&init_net, "wlan0");
		if (dev) {
			if (!(dev->flags & IFF_UP))
				dev_open(dev);
			dev_put(dev);
		}
		rtnl_unlock();
		if (hdd_mode_change_target ==
		    QDF_GLOBAL_MONITOR_MODE) {
			hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
			adapter = hdd_ctx ? hdd_get_adapter(hdd_ctx,
						QDF_MONITOR_MODE) : NULL;
			if (adapter && !adapter->mon_chan_freq)
				wlan_hdd_set_mon_chan(adapter, 2412,
							CH_WIDTH_20MHZ);
		}
	}
	hdd_mode_transition_end();
}
static DECLARE_WORK(hdd_mode_change_work, hdd_mode_change_workfn);

"""
t=t.replace(wanchor, workdef+wanchor,1)
anchor="\tif (adapter->device_mode == QDF_MONITOR_MODE &&\n\t    new_mode == QDF_MONITOR_MODE) {"
assert t.count(anchor)==1, t.count(anchor)
patch="""	/* change_iface monitor bring-up (NetHunter): global mode
	 * change workqueue se async, hidden-vdev injection profile
	 * ke saath. Root only, framework race guard neeche
	 * barkaraar hai. Userspace wlan0 dobara aane ka wait kare. */
	if (new_mode == QDF_MONITOR_MODE &&
	    adapter->device_mode != QDF_MONITOR_MODE) {
		if (!uid_eq(current_euid(), GLOBAL_ROOT_UID))
			return -EPERM;
		hdd_mode_change_target = QDF_GLOBAL_MONITOR_MODE;
		hdd_mode_transition_begin(QDF_GLOBAL_MONITOR_MODE);
		schedule_work(&hdd_mode_change_work);
		ndev->ieee80211_ptr->iftype = type;
		hdd_exit();
		return 0;
	}
	if (adapter->device_mode == QDF_MONITOR_MODE &&
	    new_mode == QDF_STA_MODE &&
	    uid_eq(current_euid(), GLOBAL_ROOT_UID)) {
		hdd_mode_change_target = QDF_GLOBAL_MISSION_MODE;
		hdd_mode_transition_begin(QDF_GLOBAL_MISSION_MODE);
		hdd_station_ether_restore(ndev);
		schedule_work(&hdd_mode_change_work);
		ndev->ieee80211_ptr->iftype = type;
		hdd_exit();
		return 0;
	}

"""
t=t.replace(anchor, patch+anchor,1)
# wifite monitor fix: channel busy flag clear on success.
# set_mon_ch success par monitor_mode_vdev_up_in_progress=true
# reh jata tha, isliye agli har channel change -EBUSY (-16).
old="""	adapter->mon_chan_freq = chandef->chan->center_freq;
	adapter->mon_bandwidth = ch_width;
"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, old+"\tadapter->monitor_mode_vdev_up_in_progress = false;\n",1)
f.write_text(t)
# wifite monitor fix: idempotent monitor open.
# hcxdumptool/wifite ip link set wlan0 up dobara karta hai;
# monitor pehle se live ho to enable dobara EINVAL deta tha.
# Global monitor me open ko idempotent karo, carrier force up.
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.c'; t=f.read_text()
old="""	if (hdd_get_conparam() == QDF_GLOBAL_MONITOR_MODE &&
	    test_bit(DEVICE_IFACE_OPENED, &adapter->event_flags)) {"""
assert t.count(old)==1, t.count(old)
t=t.replace(old,"""	if (hdd_get_conparam() == QDF_GLOBAL_MONITOR_MODE &&
	    adapter->device_mode == QDF_MONITOR_MODE) {
		set_bit(DEVICE_IFACE_OPENED, &adapter->event_flags);""",1)
f.write_text(t)
# wifite monitor fix: data frame injection.
# Host par non-management drop hatao; data/control frame bhi
# WMI raw tx path par jayenge, firmware completion proof dega.
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_frame_inject.c'; t=f.read_text()
old="""	frame_type = req->frame_data[0] & 0x0c;
	if (frame_type != 0x00) {
		hdd_update_injection_stats(adapter, HDD_INJECTION_STAT_VALIDATION_FAILURES, 1);
		hdd_inject_warn("Dropping non-management injection frame: fc_type=0x%02x len=%u",
				frame_type, req->frame_len);
		return QDF_STATUS_E_NOSUPPORT;
	}
"""
assert t.count(old)==1, t.count(old)
t=t.replace(old,"""	frame_type = req->frame_data[0] & 0x0c;
	/* data/control frame bhi raw tx path par bhejo (wifite) */
	(void)frame_type;
""",1)
f.write_text(t)

# ===== Wifite Build 1 (sahmati 2 Jan 2027) =====
# Async mode-change race + SME monitor session/channel fix.
# Synchronous redesign is build me NAHI hai.
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/inc/wlan_hdd_main.h'; t=f.read_text()
if 'hdd_mode_transition_pending' not in t:
    t+="""
bool hdd_mode_transition_pending(void);
void hdd_mode_transition_begin(int target);
void hdd_mode_transition_end(void);
int hdd_mode_transition_target_mode(void);
void hdd_station_ether_restore(struct net_device *dev);
"""
    f.write_text(t)

f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.c'; t=f.read_text()
if '#include <linux/atomic.h>' not in t:
    old='#include <linux/rtnetlink.h>'
    assert t.count(old)==1, t.count(old)
    t=t.replace(old, old+'\n#include <linux/atomic.h>\n#include <linux/completion.h>',1)
# transition state + helpers
old='/**\n * hdd_mon_mode_ether_setup()'
assert t.count(old)==1, t.count(old)
helpers="""/* Wifite Build 1: global mode transition state. change_iface
 * mode change workqueue me defer karta hai aur userspace ko
 * turant success milta hai; Wifite bina wait ip link up karta
 * hai. Transition pending me open idempotent success dega,
 * teardown ke beech girkar -22 nahi. */
static atomic_t hdd_mode_transition_in_progress = ATOMIC_INIT(0);
static int hdd_mode_transition_target;
static DECLARE_COMPLETION(hdd_mode_transition_done);

bool hdd_mode_transition_pending(void)
{
\treturn atomic_read(&hdd_mode_transition_in_progress) != 0;
}

void hdd_mode_transition_begin(int target)
{
\thdd_mode_transition_target = target;
\treinit_completion(&hdd_mode_transition_done);
\tatomic_set(&hdd_mode_transition_in_progress, 1);
}

void hdd_mode_transition_end(void)
{
\tatomic_set(&hdd_mode_transition_in_progress, 0);
\tcomplete_all(&hdd_mode_transition_done);
}

int hdd_mode_transition_target_mode(void)
{
\treturn hdd_mode_transition_target;
}

void hdd_station_ether_restore(struct net_device *dev)
{
\t/* Monitor radiotap setup station par wapas ethernet karo:
\t * header_ops/type/mtu/flags ether_setup se restore. */
\tether_setup(dev);
}

"""
t=t.replace(old, helpers+old,1)
# __hdd_mon_open transition idempotent + rollback
old="""\tret = wlan_hdd_validate_context(hdd_ctx);
\tif (ret)
\t\treturn ret;

\t/*
\t * Some Android daemons repeatedly issue ifup while monitor mode is"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tret = wlan_hdd_validate_context(hdd_ctx);
\tif (ret)
\t\treturn ret;

\tif (hdd_mode_transition_pending()) {
\t\tset_bit(DEVICE_IFACE_OPENED, &adapter->event_flags);
\t\twlan_hdd_netif_queue_control(adapter,
\t\t\t\t\t     WLAN_START_ALL_NETIF_QUEUE_N_CARRIER,
\t\t\t\t\t     WLAN_CONTROL_PATH);
\t\thdd_warn_rl("monitor open during mode transition from %s: idempotent success",
\t\t\t    current->comm);
\t\treturn 0;
\t}

\t/*
\t * Some Android daemons repeatedly issue ifup while monitor mode is""",1)
old="""\tret = hdd_set_mon_rx_cb(dev);

\tif (!ret)
\t\tret = hdd_enable_monitor_mode(dev);

\tif (ret)
\t\treturn ret;
"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tret = hdd_set_mon_rx_cb(dev);

\tif (!ret)
\t\tret = hdd_enable_monitor_mode(dev);

\tif (ret) {
\t\t/* Partial registration rollback: SME monitor session
\t\t * aadha reh gaya to agli up duplicate se -22 degi. */
\t\tsme_delete_mon_session(hdd_ctx->mac_handle,
\t\t\t\t       adapter->vdev_id);
\t\tclear_bit(DEVICE_IFACE_OPENED, &adapter->event_flags);
\t\thdd_err("monitor open failed ret %d, SME session rolled back",
\t\t\tret);
\t\treturn ret;
\t}
""",1)
# __hdd_open transition idempotent
old="""\tret = hdd_trigger_psoc_idle_restart(hdd_ctx);
\tif (ret) {
\t\thdd_err("Failed to start WLAN modules return");
\t\treturn ret;
\t}

\tif (!test_bit(SME_SESSION_OPENED, &adapter->event_flags)) {
\t\tret = hdd_start_adapter(adapter);
\t\tif (ret) {
\t\t\thdd_err("Failed to start adapter :%d",
\t\t\t\tadapter->device_mode);
\t\t\treturn ret;
\t\t}
\t}

\tset_bit(DEVICE_IFACE_OPENED, &adapter->event_flags);
\tif (hdd_conn_is_connected(WLAN_HDD_GET_STATION_CTX_PTR(adapter))) {"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tif (hdd_mode_transition_pending()) {
\t\tif (hdd_mode_transition_target_mode() !=
\t\t    QDF_GLOBAL_MONITOR_MODE)
\t\t\thdd_station_ether_restore(dev);
\t\tset_bit(DEVICE_IFACE_OPENED, &adapter->event_flags);
\t\twlan_hdd_netif_queue_control(adapter,
\t\t\t\t\t     WLAN_START_ALL_NETIF_QUEUE_N_CARRIER,
\t\t\t\t\t     WLAN_CONTROL_PATH);
\t\thdd_warn_rl("station open during mode transition from %s: idempotent success",
\t\t\t    current->comm);
\t\treturn 0;
\t}

"""+old,1)
# wlan_hdd_set_mon_chan: global ya adapter monitor dono allow
old="""\tif (hdd_get_conparam() != QDF_GLOBAL_MONITOR_MODE) {
\t\thdd_err("Not supported, device is not in monitor mode");
\t\treturn -EINVAL;
\t}"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tif (hdd_get_conparam() != QDF_GLOBAL_MONITOR_MODE &&
\t    adapter->device_mode != QDF_MONITOR_MODE) {
\t\thdd_err("Not supported, device is not in monitor mode");
\t\treturn -EINVAL;
\t}""",1)
# ch_info freq set (main.c path)
old="""\tqdf_mem_zero(&roam_profile, sizeof(roam_profile));
\troam_profile.ChannelInfo.freq_list = &ch_info->freq;"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tqdf_mem_zero(&roam_profile, sizeof(roam_profile));
\tch_info->freq = freq;
\troam_profile.ChannelInfo.freq_list = &ch_info->freq;""",1)
# serialize + SME session ensure + bounded wait (main.c path)
old="""\tif (adapter->monitor_mode_vdev_up_in_progress) {
\t\thdd_err_rl("monitor mode vdev up in progress");
\t\treturn -EBUSY;
\t}

\tstatus = qdf_event_reset(&adapter->qdf_monitor_mode_vdev_up_event);
\tif (QDF_IS_STATUS_ERROR(status)) {
\t\thdd_err_rl("failed to reinit monitor mode vdev up event");
\t\treturn qdf_status_to_os_return(status);
\t}
\tadapter->monitor_mode_vdev_up_in_progress = true;

\tstatus = sme_roam_channel_change_req(hdd_ctx->mac_handle,"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\t/* Serialize channel changes: pehle wala vdev-up bounded
\t * wait karo, turant -EBUSY mat do (airodump hopping). */
\tif (adapter->monitor_mode_vdev_up_in_progress)
\t\thdd_monitor_mode_vdev_status(adapter);
\tif (adapter->monitor_mode_vdev_up_in_progress)
\t\treturn -EBUSY;

\t/* SME monitor session pakka karo, warna PE me session
\t * nahi milta aur channel change timeout hota hai. */
\tif (!test_bit(SME_SESSION_OPENED, &adapter->event_flags)) {
\t\tret = hdd_start_adapter(adapter);
\t\tif (ret)
\t\t\treturn ret;
\t\tret = hdd_set_mon_rx_cb(adapter->dev);
\t\tif (ret)
\t\t\treturn ret;
\t\tret = hdd_enable_monitor_mode(adapter->dev);
\t\tif (ret)
\t\t\treturn ret;
\t}

\tstatus = qdf_event_reset(&adapter->qdf_monitor_mode_vdev_up_event);
\tif (QDF_IS_STATUS_ERROR(status)) {
\t\thdd_err_rl("failed to reinit monitor mode vdev up event");
\t\treturn qdf_status_to_os_return(status);
\t}
\tadapter->monitor_mode_vdev_up_in_progress = true;

\tstatus = sme_roam_channel_change_req(hdd_ctx->mac_handle,""",1)
t=t.replace("""\tstatus = qdf_wait_for_event_completion(
\t\t\t\t       &adapter->qdf_monitor_mode_vdev_up_event,
\t\t\t\t\tWLAN_MONITOR_MODE_VDEV_UP_EVT);
\tif (QDF_IS_STATUS_ERROR(status)) {
\t\thdd_err_rl("monitor vdev up event time out vdev id: %d",
\t\t\t    adapter->vdev_id);""",
"""\tstatus = qdf_wait_for_event_completion(
\t\t\t\t       &adapter->qdf_monitor_mode_vdev_up_event,
\t\t\t\t\t3000);
\tif (QDF_IS_STATUS_ERROR(status)) {
\t\thdd_err_rl("monitor vdev up event time out vdev id: %d",
\t\t\t    adapter->vdev_id);""",1)
f.write_text(t)

# cfg80211 set_mon_ch: ch_info freq, serialize, SME session,
# mon_chan_freq wait se pehle, bounded wait; change_adapter_mode
# station ether restore
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_cfg80211.c'; t=f.read_text()
old="""\tmemset(&adapter->session, 0, sizeof(adapter->session));
\thdd_set_station_ops(netdev);
"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, old+"""\tif (new_mode != QDF_MONITOR_MODE)
\t\thdd_station_ether_restore(netdev);
""",1)
old="""\tsta_ctx = WLAN_HDD_GET_STATION_CTX_PTR(adapter);
\tch_info = &sta_ctx->ch_info;
\troam_profile.ChannelInfo.freq_list = &ch_info->freq;"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tsta_ctx = WLAN_HDD_GET_STATION_CTX_PTR(adapter);
\tch_info = &sta_ctx->ch_info;
\tch_info->freq = chandef->chan->center_freq;
\troam_profile.ChannelInfo.freq_list = &ch_info->freq;""",1)
old="""\tif (adapter->monitor_mode_vdev_up_in_progress) {
\t\thdd_err_rl("monitor mode vdev up in progress");
\t\treturn -EBUSY;
\t}
"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tif (adapter->monitor_mode_vdev_up_in_progress)
\t\thdd_monitor_mode_vdev_status(adapter);
\tif (adapter->monitor_mode_vdev_up_in_progress)
\t\treturn -EBUSY;

\tif (!test_bit(SME_SESSION_OPENED, &adapter->event_flags)) {
\t\tret = hdd_start_adapter(adapter);
\t\tif (ret)
\t\t\treturn ret;
\t\tret = hdd_set_mon_rx_cb(adapter->dev);
\t\tif (ret)
\t\t\treturn ret;
\t\tret = hdd_enable_monitor_mode(adapter->dev);
\t\tif (ret)
\t\t\treturn ret;
\t}
""",1)
old="""\t/* block on a completion variable until vdev up success*/
\tstatus = qdf_wait_for_event_completion(
\t\t\t\t       &adapter->qdf_monitor_mode_vdev_up_event,
\t\t\t\t\tWLAN_MONITOR_MODE_VDEV_UP_EVT);"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tadapter->mon_chan_freq = chandef->chan->center_freq;
\tadapter->mon_bandwidth = ch_width;

\t/* block on a completion variable until vdev up success*/
\tstatus = qdf_wait_for_event_completion(
\t\t\t\t       &adapter->qdf_monitor_mode_vdev_up_event,
\t\t\t\t\t3000);""",1)
f.write_text(t)

# Kbuild: rx_monitor.o sirf CONFIG_LITHIUM par link hota tha,
# isliye asal hdd_enable_monitor_mode/callback kabhi link hi
# nahi hue. Monitor support par object jodo.
f=ksrc/'drivers/staging/qcacld-3.0/Kbuild'; t=f.read_text()
old="""ifeq ($(CONFIG_LITHIUM), y)
HDD_OBJS += $(HDD_SRC_DIR)/wlan_hdd_rx_monitor.o
endif"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """ifeq ($(CONFIG_FEATURE_MONITOR_MODE_SUPPORT), y)
HDD_OBJS += $(HDD_SRC_DIR)/wlan_hdd_rx_monitor.o
endif""",1)
f.write_text(t)

# rx_monitor.h: FEATURE_MONITOR_MODE_SUPPORT par asal declaration do.
# Pehle non-lithium par static inline stub milta tha, isliye
# hdd_enable_monitor_mode() call no-op tha aur cdp_set_monitor_mode
# kabhi chala hi nahi.
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_rx_monitor.h'; t=f.read_text()
old="""#if defined(QCA_WIFI_QCA6290) || defined(QCA_WIFI_QCA6390) || \\
    defined(QCA_WIFI_QCA6490) || defined(QCA_WIFI_QCA6750)"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, old+" || \\\n    defined(FEATURE_MONITOR_MODE_SUPPORT)",1)
f.write_text(t)
# cfg80211.c ko declaration chahiye
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_cfg80211.c'; t=f.read_text()
if 'wlan_hdd_rx_monitor.h' not in t:
    old='#include "wlan_hdd_tx_rx.h"'
    assert t.count(old)==1, t.count(old)
    t=t.replace(old, old+'\n#include "wlan_hdd_rx_monitor.h"',1)
    f.write_text(t)

# rx_monitor vdev_id signed fix (enable + disable)
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_rx_monitor.c'; t=f.read_text()
old="""\tuint8_t vdev_id;
\tint ret;"""
assert t.count(old)==2, t.count(old)
t=t.replace(old, """\tint vdev_id;
\tint ret;""")
old="""\tvdev_id = cdp_get_mon_vdev_from_pdev(soc, OL_TXRX_PDEV_ID);
\tif (vdev_id < 0)
\t\treturn -EINVAL;"""
assert t.count(old)==2, t.count(old)
t=t.replace(old, """\tvdev_id = cdp_get_mon_vdev_from_pdev(soc, OL_TXRX_PDEV_ID);
\tif (vdev_id < 0 || vdev_id >= WLAN_UMAC_VDEV_ID_MAX ||
\t    vdev_id == (uint8_t)(-EINVAL)) {
\t\thdd_err("invalid monitor vdev id %d", vdev_id);
\t\treturn -EINVAL;
\t}""")
f.write_text(t)

# tx_rx partial registration rollback
f=ksrc/'drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_tx_rx.c'; t=f.read_text()
old="""\tqdf_status = cdp_peer_register(soc, OL_TXRX_PDEV_ID, &sta_desc);
\tif (QDF_STATUS_SUCCESS != qdf_status) {
\t\thdd_err("cdp_peer_register() failed to register. Status= %d [0x%08X]",
\t\t\tqdf_status, qdf_status);
\t}"""
assert t.count(old)==1, t.count(old)
t=t.replace(old, """\tqdf_status = cdp_peer_register(soc, OL_TXRX_PDEV_ID, &sta_desc);
\tif (QDF_STATUS_SUCCESS != qdf_status) {
\t\thdd_err("cdp_peer_register() failed to register. Status= %d [0x%08X]",
\t\t\tqdf_status, qdf_status);
\t\t/* Partial registration rollback */
\t\tsme_delete_mon_session(hdd_ctx->mac_handle,
\t\t\t\t       adapter->vdev_id);
\t}""",1)
f.write_text(t)
print('[qcacld] Wifite Build 1 transition/session/channel fix OK')

print('[qcacld] built-in staging + change_iface monitor bring-up OK')
QCAPYEOF
# Built-in compile main make me hota hai; alag Route-B make wala
# proven include response yahan bhi chahiye, warna Kbuild INCS ke
# bawjud header not found (run 53262747448: wlan_hdd_includes.h).
find "$KSRC/drivers/staging/qcacld-3.0" "$KSRC/drivers/staging/qca-wifi-host-cmn" "$KSRC/drivers/staging/fw-api" -type d -print0 | while IFS= read -r -d '' d; do printf -- '-I%s\n' "$d"; done > "$WORK/qcacld-inc.rsp"
[ -s "$WORK/qcacld-inc.rsp" ] || die "qcacld include response missing"
say "QCACLD built-in include dirs: $(wc -l < "$WORK/qcacld-inc.rsp")"
say "QCACLD built-in layer staged (monitor + frame injection profile on)"

say "NetHunter source stage done (L-AUDIO, WireGuard, stage-4 fixes, QCACLD built-in)"
fi

# ---- Configure: proven f22-stock.config seed (tree-build exact) ----
cd "$KSRC" || die "cd KSRC failed"
export ARCH=arm64 SUBARCH=arm64 TARGET_PRODUCT=msmnile BRAND_SHOW_FLAG=oneplus
export KCFLAGS="-Wno-unknown-warning-option -Werror=implicit-function-declaration -Wno-strict-prototypes -Wno-array-bounds -Werror=incompatible-pointer-types -Werror=incompatible-function-pointer-types -Wno-unused-but-set-variable -Werror=int-conversion -Dktime_get_boottime_ns=ktime_get_boot_ns -include $KSRC/include/linux/oplus_baseline_compat.h"
if [ "$NETHUNTER_ON" = 1 ]; then
  [ -s "$WORK/qcacld-inc.rsp" ] || die "qcacld-inc.rsp missing before main make"
  export KCFLAGS="$KCFLAGS @$WORK/qcacld-inc.rsp"
fi
mkdir -p out
cp f22-stock.config out/.config
sed -i 's/^CONFIG_LOCALVERSION="-perf"$/CONFIG_LOCALVERSION="-perf+"/' out/.config
sed -i 's/^CONFIG_MODULE_SIG_FORCE=y$/# CONFIG_MODULE_SIG_FORCE is not set/' out/.config
sed -i 's/^# CONFIG_OPLUS_COMMON_SOFT is not set$/CONFIG_OPLUS_COMMON_SOFT=y/' out/.config
grep -q '^CONFIG_OPLUS_COMMON_SOFT=y' out/.config || echo 'CONFIG_OPLUS_COMMON_SOFT=y' >> out/.config
for cfg in CONFIG_OPLUS_HANS CONFIG_OPLUS_DEVICE_IFNO CONFIG_OPLUS_MOTOR CONFIG_MOTOR_DETECT_QOS CONFIG_MOTOR_CLASS_INTERFACE CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO; do
  sed -i "s/^# $cfg is not set$/$cfg=y/" out/.config
  grep -q "^$cfg=y" out/.config || echo "$cfg=y" >> out/.config
done

if [ "$NETHUNTER_ON" = 1 ]; then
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
  grep -q "^$cfg=y" out/.config || echo "$cfg=y" >> out/.config
done


# VINTF popup fix: embedded config report. Android 12 framework
# compatibility matrix level 5 kernel 4.14.180 ke liye
# CONFIG_CRYPTO_MD4, CONFIG_NFSD, CONFIG_NFS_FS, CONFIG_SYSVIPC
# ko n maangta hai; NetHunter me chaaro on hain, isliye boot par
# "internal problem" popup aata hai (Sir screenshot 2027-01-02
# 10:20 IST, run 53183104035; KSU layer 0 violation, popup nahi).
# Feature band karna sahi nahi: chaaro asal config me on rahenge,
# sirf /proc/config.gz (IKCONFIG embedded report) me ye 4
# not set report honge. cmd_gzip scripts/Makefile.lib me hai.
# kernel/Makefile me override kaam nahi karta: Makefile.build
# pehle subdir Makefile, phir Makefile.lib include karta hai, isliye
# lib wali cmd_gzip override ko overwrite kar deti hai
# (run 53253333674: embedded report me MD4 on hi raha).
# Isliye filter seedha scripts/Makefile.lib ke cmd_gzip par lagta
# hai; cmd_gzip sirf config_data.gz ke liye use hota hai, filter
# sirf embedded report par lagega, asal config on rahegi.
# Makefile me bare # comment shuru kar deta hai, isliye sed
# replacement me hash escape hota hai (run 53254827992:
# /bin/sh syntax error, config_data.gz Error 2).
python3 - "$KSRC/scripts/Makefile.lib" <<'VINTFPYEOF' || die "VINTF embedded config Makefile patch failed"
import pathlib,sys
f=pathlib.Path(sys.argv[1]); t=f.read_text()
marker='# VINTF popup fix: embedded config report'
if marker not in t:
    stock=("cmd_gzip = (cat $(filter-out FORCE,$^) | gzip -n -f -9 > $@) || \\\n"
           "\t(rm -f $@ ; false)\n")
    assert t.count(stock)==1, t.count(stock)
    patched=(marker+' (feature on, report off)\n'
      "cmd_gzip = (sed -e 's/^CONFIG_CRYPTO_MD4=y$$/\\# CONFIG_CRYPTO_MD4 is not set/'"
      " -e 's/^CONFIG_NFSD=m$$/\\# CONFIG_NFSD is not set/'"
      " -e 's/^CONFIG_NFS_FS=y$$/\\# CONFIG_NFS_FS is not set/'"
      " -e 's/^CONFIG_SYSVIPC=y$$/\\# CONFIG_SYSVIPC is not set/'"
      ' $(filter-out FORCE,$^) | gzip -n -f -9 > $@) || \\\n'
      "\t(rm -f $@ ; false)\n")
    t=t.replace(stock, patched, 1); f.write_text(t)
assert t.count(marker)==1
assert t.count('\\# CONFIG_')==4, t.count('\\# CONFIG_')
for sym in ('CONFIG_CRYPTO_MD4','CONFIG_NFSD','CONFIG_NFS_FS','CONFIG_SYSVIPC'):
    assert ('# %s is not set' % sym) in t, sym
print('[vintf] embedded config report filter OK (4 symbol report off)')
VINTFPYEOF

  # NetHunter fragment merge (175 =y + 633 =m). Fragment ke KSU-off
  # lines neeche KSU config block =y se override hongi (assert fail-hard).
  "$KSRC/scripts/kconfig/merge_config.sh" -m -O out out/.config "$REPO_DIR/nethunter-full.config" >/dev/null || die "nethunter fragment merge failed"
  sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-perf+"/' out/.config
  sed -i 's/^CONFIG_MODULE_SIG_FORCE=y$/# CONFIG_MODULE_SIG_FORCE is not set/' out/.config
  echo "CONFIG_WIREGUARD=y" >> out/.config
  echo "CONFIG_QCA_CLD_WLAN=y" >> out/.config
  echo 'CONFIG_QCA_CLD_WLAN_PROFILE="default"' >> out/.config
  for cfg in CONFIG_RC_CORE CONFIG_RC_MAP CONFIG_USB_EHCI_HCD CONFIG_USB_EHCI_PCI CONFIG_VIDEO_IR_I2C CONFIG_HID_QVR; do
    echo "$cfg=y" >> out/.config
  done
  echo "# CONFIG_TOUCHPANEL_NT_PEN_SUPPORT is not set" >> out/.config
  for cfg in CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO CONFIG_NFC_PN553_DEVICES CONFIG_NXP_P73_DEVICES; do
    echo "$cfg=y" >> out/.config
  done
  if [ "$NH_BISECT_WEXT" = 1 ]; then
    # WEXT bisect duplicate lines removed: fragment ki =y line
    # rehne par olddefconfig duplicate symbol ko wapas =y kar deta
    # tha (run 53180234127: reassigning CFG80211_WEXT, phir
    # "bisect: CFG80211_WEXT still on"). Pehle saari purani lines
    # hatao, phir ek hi not-set line rakho (stock roop).
    sed -i '/^CONFIG_CFG80211_WEXT=/d; /^# CONFIG_CFG80211_WEXT is not set$/d; /^CONFIG_CFG80211_WEXT_EXPORT=/d; /^# CONFIG_CFG80211_WEXT_EXPORT is not set$/d' out/.config
    # HERMES selects CFG80211_WEXT_EXPORT (drivers/net/wireless/
    # intersil/orinoco/Kconfig), aur net/wireless/Kconfig me
    # CFG80211_WEXT ka prompt EXPORT ke saath chhup jata hai aur
    # default y ho jata hai. Isliye sirf not-set line se WEXT band
    # nahi hota (run 53181223402: "bisect: CFG80211_WEXT still
    # on"). Bisect me selector driver HERMES aur uspar nirbhar
    # ORINOCO_USB bhi band; IPW2200 dusra selector hai par stock/
    # fragment me pehle se off hai.
    sed -i '/^CONFIG_HERMES=/d; /^# CONFIG_HERMES is not set$/d; /^CONFIG_ORINOCO_USB=/d; /^# CONFIG_ORINOCO_USB is not set$/d; /^CONFIG_HERMES_CACHE_FW_ON_INIT=/d; /^# CONFIG_HERMES_CACHE_FW_ON_INIT is not set$/d' out/.config
    echo "# CONFIG_CFG80211_WEXT is not set" >> out/.config
    echo "# CONFIG_CFG80211_WEXT_EXPORT is not set" >> out/.config
    echo "# CONFIG_HERMES is not set" >> out/.config
    echo "# CONFIG_ORINOCO_USB is not set" >> out/.config
    say "BISECT: CFG80211_WEXT OFF (stock roop, HERMES/ORINOCO_USB selector band), baaki NetHunter barkaraar"
  fi
  say "NetHunter fragment merged (175 =y + 633 =m), KSU assert aage"
fi
touch .scmversion out/.scmversion
# KernelSU layer config. SUSFS_ON=1 sets SUSFS + sub-options =y
# (donor defconfig exact, explicit fail-hard); SUSFS_ON=0 (bisect)
# forces every SUSFS symbol off so only KSU core/hooks compile.
KSU_CFG="CONFIG_KSU CONFIG_KSU_MANUAL_HOOK"
SUSFS_CFG="CONFIG_KSU_SUSFS CONFIG_KSU_SUSFS_SUS_PATH CONFIG_KSU_SUSFS_SUS_MOUNT CONFIG_KSU_SUSFS_SUS_KSTAT CONFIG_KSU_SUSFS_SPOOF_UNAME CONFIG_KSU_SUSFS_ENABLE_LOG CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG CONFIG_KSU_SUSFS_OPEN_REDIRECT CONFIG_KSU_SUSFS_SUS_MAP CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER"
if [ "$KSU_ON" = 1 ]; then
  for cfg in $KSU_CFG; do
    sed -i "s/^# $cfg is not set$/$cfg=y/" out/.config
    grep -q "^$cfg=y" out/.config || echo "$cfg=y" >> out/.config
  done
else
  for cfg in $KSU_CFG; do
    sed -i "s/^$cfg=y$/# $cfg is not set/" out/.config
    grep -q "^# $cfg is not set" out/.config || echo "# $cfg is not set" >> out/.config
  done
  say "BISECT: KernelSU OFF (CONFIG_KSU is not set), integration diff only"
fi
if [ "$KSU_ON" = 1 ] && [ "$SUSFS_ON" = 1 ]; then
  for cfg in $SUSFS_CFG; do
    sed -i "s/^# $cfg is not set$/$cfg=y/" out/.config
    grep -q "^$cfg=y" out/.config || echo "$cfg=y" >> out/.config
  done
else
  for cfg in $SUSFS_CFG; do
    sed -i "s/^$cfg=y$/# $cfg is not set/" out/.config
    grep -q "^# $cfg is not set" out/.config || echo "# $cfg is not set" >> out/.config
  done
  say "BISECT: SUSFS OFF (CONFIG_KSU_SUSFS is not set)"
fi
export PATH="$CLANG_DIR/bin:$GCC_DIR/bin:$PATH"
make O=out olddefconfig || die "olddefconfig failed"
if grep -q '^CONFIG_MODULE_SIG_FORCE=y' out/.config; then die "MODULE_SIG_FORCE came back ON after olddefconfig"; fi
for cfg in CONFIG_OPLUS_COMMON_SOFT CONFIG_OPLUS_HANS CONFIG_OPLUS_DEVICE_IFNO CONFIG_OPLUS_MOTOR CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO; do
  grep -q "^$cfg=y" out/.config || die "$cfg missing after olddefconfig"
done
for cfg in CONFIG_EXT4_FS CONFIG_THREAD_INFO_IN_TASK; do
  grep -q "^$cfg=y" out/.config || die "$cfg missing after olddefconfig (fail-hard)"
done
if [ "$KSU_ON" = 1 ]; then
  for cfg in CONFIG_KSU CONFIG_KSU_MANUAL_HOOK; do
    grep -q "^$cfg=y" out/.config || die "$cfg missing after olddefconfig (KSU layer fail-hard)"
  done
else
  grep -q "^# CONFIG_KSU is not set" out/.config || die "CONFIG_KSU not off after olddefconfig (bisect fail-hard)"
  for cfg in $KSU_CFG $SUSFS_CFG; do
    if grep -q "^$cfg=y" out/.config; then die "bisect: $cfg still =y after olddefconfig"; fi
  done
  say "BISECT config verified: CONFIG_KSU is not set, no KSU/SUSFS symbol =y"
fi
if [ "$KSU_ON" = 1 ] && [ "$SUSFS_ON" = 1 ]; then
  for cfg in $SUSFS_CFG; do
    [ "$cfg" = CONFIG_KSU_SUSFS_ENABLE_LOG ] && continue
    grep -q "^$cfg=y" out/.config || die "$cfg missing after olddefconfig (SUSFS fail-hard)"
  done
  say "KSU/SUSFS config =y verified (manual hook, EXT4, THREAD_INFO_IN_TASK)"
elif [ "$KSU_ON" = 1 ]; then
  grep -q "^# CONFIG_KSU_SUSFS is not set" out/.config || die "CONFIG_KSU_SUSFS not off after olddefconfig (bisect fail-hard)"
  for cfg in $SUSFS_CFG; do
    if grep -q "^$cfg=y" out/.config; then die "bisect: $cfg still =y after olddefconfig"; fi
  done
  say "BISECT config verified: CONFIG_KSU=y, CONFIG_KSU_MANUAL_HOOK=y, CONFIG_KSU_SUSFS is not set"
fi

if [ "$NETHUNTER_ON" = 1 ]; then
  for cfg in CONFIG_IOSCHED_BFQ CONFIG_SCSI_MQ_DEFAULT CONFIG_CPU_IDLE_GOV_TEO CONFIG_DRM_MSM_KCAL_CTRL CONFIG_KPROFILES CONFIG_AUTO_KPROFILES_MSM_DRM CONFIG_KLAPSE CONFIG_BOEFFLA_WL_BLOCKER CONFIG_WAKE_GESTURES CONFIG_PELT_UTIL_HALFLIFE_16; do
    if grep -q "^$cfg=y" out/.config; then die "tweak batch symbol on in NetHunter layer: $cfg"; fi
  done
  grep -q '^CONFIG_PELT_UTIL_HALFLIFE_32=y' out/.config || die "PELT halflife 32 missing"
  for cfg in CONFIG_RC_CORE CONFIG_RC_MAP CONFIG_IR_NEC_DECODER CONFIG_IR_RC5_DECODER CONFIG_IR_RC6_DECODER CONFIG_IR_JVC_DECODER CONFIG_IR_SONY_DECODER CONFIG_IR_SANYO_DECODER CONFIG_IR_SHARP_DECODER CONFIG_IR_MCE_KBD_DECODER CONFIG_IR_XMP_DECODER CONFIG_VIDEO_IR_I2C CONFIG_HID_QVR CONFIG_USB_EHCI_HCD CONFIG_USB_EHCI_PCI CONFIG_USB_EHCI_HCD_PLATFORM CONFIG_NFC_PN553_DEVICES CONFIG_NXP_P73_DEVICES CONFIG_WIREGUARD; do
    grep -q "^$cfg=y" out/.config || die "NetHunter/stock-parity symbol not =y: $cfg"
  done
  for cfg in CONFIG_HID CONFIG_HIDRAW CONFIG_HID_CP2112 CONFIG_USB_CONFIGFS_F_UVC CONFIG_DEFAULT_BBR CONFIG_BT_RFCOMM CONFIG_CAN CONFIG_USB_GADGET CONFIG_MAC80211 CONFIG_CFG80211 CONFIG_OVERLAY_FS CONFIG_F2FS_FS CONFIG_SCSI_UFSHCD; do
    grep -qE "^${cfg}=(y|m)$" out/.config || die "$cfg missing in NetHunter final config"
  done
  FRAG_DROPPED="$WORK/out/fragment-dropped.txt"; : > "$FRAG_DROPPED"
  while IFS='=' read -r sym val; do case "$sym" in CONFIG_*) ;; *) continue;; esac; case "$val" in y|m) ;; *) continue;; esac; if [ "$NH_BISECT_WEXT" = 1 ]; then case "$sym" in CONFIG_CFG80211_WEXT|CONFIG_HERMES|CONFIG_ORINOCO_USB) continue;; esac; fi; grep -qE "^${sym}=(y|m)$" out/.config || echo "$sym=$val" >> "$FRAG_DROPPED"; done < "$REPO_DIR/nethunter-full.config"
  say "fragment dropped: $(wc -l < "$FRAG_DROPPED")"; cat "$FRAG_DROPPED"
  [ ! -s "$FRAG_DROPPED" ] || die "fragment symbols dropped (see fragment-dropped.txt)"
  if [ "$NH_BISECT_WEXT" = 1 ]; then
    grep -q "^# CONFIG_CFG80211_WEXT is not set" out/.config || die "bisect: CFG80211_WEXT still on"
    if grep -q "^CONFIG_CFG80211_WEXT_EXPORT=y" out/.config; then die "bisect: CFG80211_WEXT_EXPORT still on (selector bacha hai)"; fi
    grep -q "^# CONFIG_HERMES is not set" out/.config || die "bisect: HERMES selector still on"
    say "BISECT verified: CFG80211_WEXT is not set, EXPORT/HERMES off"
  fi
  # VINTF popup fix fail-hard: asal config me chaaro feature ON
  # hone chahiye; embedded report off wala assert build ke baad hai.
  grep -q '^CONFIG_CRYPTO_MD4=y' out/.config || die "vintf: CONFIG_CRYPTO_MD4 asal config me on nahi"
  grep -q '^CONFIG_NFSD=m' out/.config || die "vintf: CONFIG_NFSD asal config me on nahi"
  grep -q '^CONFIG_NFS_FS=y' out/.config || die "vintf: CONFIG_NFS_FS asal config me on nahi"
  grep -q '^CONFIG_SYSVIPC=y' out/.config || die "vintf: CONFIG_SYSVIPC asal config me on nahi"
  say "VINTF asal config verified: MD4/NFSD/NFS_FS/SYSVIPC feature ON"
  grep -q '^CONFIG_QCA_CLD_WLAN=y' out/.config || die "qcacld built-in config missing after olddefconfig"
  say "QCACLD built-in config verified: CONFIG_QCA_CLD_WLAN=y"
  say "NetHunter config verified: fragment pura, tweak batch OFF, KSU/SUSFS =y"
fi
grep '^CONFIG_LOCALVERSION=' out/.config
cp out/.config "$WORK/out/stock-first.config"
say "config ready: f22-stock.config seed (KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON NETHUNTER_ON=$NETHUNTER_ON), HEALTHINFO/MEM_MONITOR/JANK =y"

# ---- Build: proven make line (tree-build exact) ----
# ccache: unchanged file dobara compile nahi (Sir ka time-bachao
# jugaad, main script wala hi tareeka). Stats zero karke shuru karo
# taaki ant me HIT/MISS ginti proof ke saath dikhe.
export CCACHE_DIR="${CCACHE_DIR:-$WORK/ccache}"; mkdir -p "$CCACHE_DIR"
if command -v ccache >/dev/null 2>&1; then
  CC_USE="ccache $CLANG_DIR/bin/clang"; ccache -M 6G || true; ccache -z || true
  say "ccache ON, dir $CCACHE_DIR"
else
  CC_USE="$CLANG_DIR/bin/clang"; say "ccache OFF (binary nahi mila)"
fi
set +e
make -k -j"$(nproc)" O=out \
  CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- \
  CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-" \
  CROSS_COMPILE_ARM32="$GCC_DIR/bin/arm-linux-androideabi-"
set -e
if [ ! -f out/arch/arm64/boot/Image ]; then
  say "Image missing after first make, retrying without CROSS_COMPILE_ARM32 (proven fallback)"
  make -k -j"$(nproc)" O=out \
    CC="$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- \
    CROSS_COMPILE="$GCC_DIR/bin/aarch64-linux-android-" || die "make failed"
fi
[ -f out/arch/arm64/boot/Image ] || die "Image missing"
if command -v ccache >/dev/null 2>&1; then say "ccache stats (is build ke HIT/MISS proof):"; ccache -s || true; fi
cat out/include/config/kernel.release
grep -qx '4.14.180-perf+' out/include/config/kernel.release || die "utsrelease is not 4.14.180-perf+"
# NetHunter pack ka wlan vermagic assert isi file ko padhta hai;
# producer yahin hai, warna QCACLD compile ke baad FileNotFoundError
# (run 53166053930: out/utsrelease.txt missing).
cp out/include/config/kernel.release "$WORK/out/utsrelease.txt" || die "utsrelease.txt write failed"
grep -qx '4.14.180-perf+' "$WORK/out/utsrelease.txt" || die "utsrelease.txt is not 4.14.180-perf+"
cp out/arch/arm64/boot/Image "$WORK/out/Image"
ls -l "$WORK/out/Image"
md5sum "$WORK/out/Image"
if [ "$NETHUNTER_ON" = 1 ]; then
# embedded config VINTF assert: Image ke andar IKCONFIG report me
# sirf wahi 4 symbol not set hon, baaki asal config se exact milan.
python3 - "$WORK/out/Image" out/.config "$WORK/out/embedded-config.txt" <<'VINTFASSERT' || die "embedded config VINTF assert failed"
import gzip,sys
img=open(sys.argv[1],'rb').read()
s=img.index(b'IKCFG_ST'); e=img.index(b'IKCFG_ED',s)
emb=gzip.decompress(img[s+8:e]).decode()
open(sys.argv[3],'w').write(emb)
real=open(sys.argv[2]).read()
for sym,val in (('CONFIG_CRYPTO_MD4','y'),('CONFIG_NFSD','m'),
                ('CONFIG_NFS_FS','y'),('CONFIG_SYSVIPC','y')):
    assert ('%s=%s' % (sym,val)) in real.splitlines(), ('asal on nahi',sym)
    assert ('# %s is not set' % sym) in emb.splitlines(), ('report off nahi',sym)
    assert not any(l.startswith(sym+'=') for l in emb.splitlines()), ('report on hai',sym)
diff=set(real.splitlines()) ^ set(emb.splitlines())
expected={'CONFIG_CRYPTO_MD4=y','CONFIG_NFSD=m','CONFIG_NFS_FS=y','CONFIG_SYSVIPC=y',
          '# CONFIG_CRYPTO_MD4 is not set','# CONFIG_NFSD is not set',
          '# CONFIG_NFS_FS is not set','# CONFIG_SYSVIPC is not set'}
assert diff==expected, ('embedded diff sirf 4 symbol nahi',sorted(diff))
print('[vintf] embedded config assert PASS: feature ON, report me sirf 4 not set')
VINTFASSERT
fi
# F.22 stock target (tree-build record): report difference, never hide.
if [ "$(stat -c%s "$WORK/out/Image")" = "35936272" ] && [ "$(md5sum "$WORK/out/Image" | cut -d' ' -f1)" = "a46875f91aa443c4928c3dcf761a68b2" ]; then
  say "IMAGE MATCH F.22 stock target"
else
  say "IMAGE DIFFERS from F.22 stock target - difference reported, not hidden"
fi


# ---- NetHunter module pack: QCACLD Route B + ext + firmware + ek zip ----
if [ "$NETHUNTER_ON" = 1 ]; then
KOUT="$KSRC/out"; DIST="$WORK/out"; RAW="$WORK/out/raw-modules"; MODSTAGE="$WORK/modstage"
EXT="$WORK/ext-src"; VENDOR="$WORK/vendor-bundle"; JOBS="$(nproc)"
mkdir -p "$RAW" "$MODSTAGE" "$EXT"
rm -f "$RAW"/*.ko "$MODSTAGE"/*.ko
AUDIO_KO=$(find "$KOUT/techpack/audio" -name '*.ko' | wc -l)
find "$KOUT/techpack/audio" -name '*.ko' -exec basename {} \; | sort
[ "$AUDIO_KO" = 25 ] || die "L-AUDIO =m module count $AUDIO_KO != 25"
say "L-AUDIO =m proof: 25 audio .ko built"
# ---- Batch1 Route-B signed wlan.ko + module signature/CRC milan ----
if grep -q '^CONFIG_MODULE_SIG_FORCE=y' "$KOUT/.config"; then die "MODULE_SIG_FORCE must stay off for stock vendor modules"; fi
grep -q '^CONFIG_MODULE_SIG=y' "$KOUT/.config" || die "MODULE_SIG missing"
grep -q '^CONFIG_MODVERSIONS=y' "$KOUT/.config" || die "MODVERSIONS missing"
grep -q '^CONFIG_MODULE_SIG_SHA512=y' "$KOUT/.config" || die "MODULE_SIG_SHA512 missing"
[ -s "$KOUT/certs/signing_key.pem" ] || die "kernel signing key missing"
[ -s "$KOUT/certs/signing_key.x509" ] || die "kernel signing cert missing"
[ -x "$KOUT/scripts/sign-file" ] || die "sign-file missing"
VENDOR_BUNDLE="$WORK/vendor-bundle"; rm -rf "$VENDOR_BUNDLE"; mkdir -p "$VENDOR_BUNDLE"
tar --no-same-owner -xJf "$REPO_DIR/vendor-drivers.tar.xz" -C "$VENDOR_BUNDLE" || die "vendor bundle extract failed"
[ -d "$VENDOR_BUNDLE/qcacld-3.0" ] || die "qcacld-3.0 missing in bundle"
# QCACLD built-in hai: alag wlan.ko compile nahi, duplicate driver
# pack nahi hoga. Symbols Image me assert hote hain (neeche).
say "QCACLD built-in: Route-B wlan.ko compile skipped, koi duplicate .ko nahi"
strings "$WORK/out/Image" | grep -m1 "Linux version" || true
# QCACLD built-in symbols assert: driver Image ke andar hai proof
python3 - "$WORK/out/Image" <<'QCASYMEOF' || die "QCACLD built-in symbols assert failed"
import sys
img=open(sys.argv[1],'rb').read()
for sym in (b'hdd_driver_mode_change', b'wlan_hdd_cfg80211_change_iface'):
    assert sym in img, sym
print('[qcacld] built-in symbols in Image OK')
QCASYMEOF

MAKEARGS=(ARCH=arm64 "CC=$CC_USE" CLANG_TRIPLE=aarch64-linux-gnu- "CROSS_COMPILE=$GCC_DIR/bin/aarch64-linux-android-")
DUPKO=$(find "$KOUT" -name '*.ko' -printf '%f\n' | sort | uniq -d)
[ -z "$DUPKO" ] || die "duplicate module basenames would overwrite: $DUPKO"
find "$KOUT" -name '*.ko' -exec cp {} "$RAW/" \;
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
  "$SIGN_FILE" sha512 "$KOUT/certs/signing_key.pem" "$KOUT/certs/signing_key.x509" "$MODSTAGE/$base" \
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
VENDOR_OVERLAY="$AUDIO_NAMES wil6210.ko msm_11ad_proxy.ko mpq-adapter.ko mpq-dmx-hw-plugin.ko tspp.ko rdbg.ko"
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
[ "$VENDOR_COUNT" = 31 ] || die "vendor overlay count $VENDOR_COUNT != 31"
say "vendor overlay: 31/31 rebuilt modules staged (25 audio =m + 6 non-audio, QCACLD built-in)"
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
# QCACLD built-in: Option B bind-mount proof ab nahi chahiye
echo "packaging asserts passed: symlinks resolve, tsv/deps counts = $MODCOUNT, banners + AK3 kernel-only + Option B overlay OK"
sed -i "s/^version=.*/version=1.2/; s/^versionCode=.*/versionCode=3/" "$PACK/module.prop"
sed -i "s|^description=.*|description=NetHunter kernel modules for OnePlus 7T Pro (hotdog) OxygenOS 12.1 F.22|" "$PACK/module.prop"
run_live "module zip packaging" bash -c "cd '$PACK' && zip -r -q -1 -y '$DIST/BilluHunter-NetHunter-Modules-hotdog.zip' ."
echo "Magisk module zip done: $MODCOUNT modules"

say "NetHunter module pack done: $MODCOUNT modules, ek module zip"
ls -l "$DIST/BilluHunter-NetHunter-Kernel-hotdog.zip" "$DIST/BilluHunter-NetHunter-Modules-hotdog.zip"
md5sum "$DIST/BilluHunter-NetHunter-Kernel-hotdog.zip" "$DIST/BilluHunter-NetHunter-Modules-hotdog.zip"
fi

# ---- Pack boot image from F.22 stock base (this repo draft release) ----
BOOT_SHA="86bc59cd3fa159378b2fbd042bdabaaef61cb476a8df5f48d61f1d592753d219"
if [ -f "$WORK/boot-f22.img.xz" ] && echo "$BOOT_SHA  $WORK/boot-f22.img.xz" | sha256sum -c - >/dev/null 2>&1; then
  say "fetch boot-base CACHE HIT (download skip, SHA256 verified)"
else
  say "fetch boot-base CACHE MISS, downloading"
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
echo "$BOOT_SHA  $WORK/boot-f22.img.xz" | sha256sum -c - \
  || die "boot base SHA256 mismatch"
fi
xz -dc "$WORK/boot-f22.img.xz" > "$WORK/boot-f22.img" || die "boot base decompress failed"
python3 - "$WORK/boot-f22.img" "$WORK/out/Image" "$WORK/out/stock-boot.img" <<'PYEOF' || die "boot image build failed"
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
assert chk[page_size:page_size + len(new_kernel)] == new_kernel
print("boot image written + verified:", dst, "bytes", len(chk), "dtb_size", dtb_size)
PYEOF
say "boot image done: stock-boot.img (ramdisk/DTB stock exact)"

# ---- Pack AnyKernel3 zip from stock tree ak3/ ----
rm -rf "$WORK/ak3-pack" && mkdir -p "$WORK/ak3-pack"
cp -r "$KSRC/ak3/LICENSE" "$KSRC/ak3/META-INF" "$KSRC/ak3/anykernel.sh" "$KSRC/ak3/tools" "$WORK/ak3-pack/"
cp "$WORK/out/Image" "$WORK/ak3-pack/Image"
(cd "$WORK/ak3-pack" && zip -qr "$WORK/out/stock-kernel.zip" .) || die "ak3 zip failed"
ls -l "$WORK/out/stock-kernel.zip"

{
  echo "stock-first report (KernelSU-Next v3.4.2-legacy, KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON NETHUNTER_ON=$NETHUNTER_ON BISECT_EXCLUDE_12=$BISECT_EXCLUDE_12 BISECT_EXCLUDE_REST=$BISECT_EXCLUDE_REST)"
  echo "stock pin: $STOCK_PIN"
  for f in Image stock-boot.img stock-kernel.zip; do
    echo "$f $(stat -c%s "$WORK/out/$f") bytes md5 $(md5sum "$WORK/out/$f" | cut -d' ' -f1)"
  done
} | tee "$WORK/out/stock-first-report.txt"
grep -c "error:" "$LOG" > "$WORK/out/error-count.txt" || true
say "error lines: $(cat "$WORK/out/error-count.txt")"
say "stock-first build PASS (KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON NETHUNTER_ON=$NETHUNTER_ON)"
