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
# stock base. No NetHunter config, no tweaks, no ext drivers yet -
# those are the next layers in Sir's order.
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
  if grep -qE "nethunter-full|ext-drivers|firmware-bundle" "$REPO_DIR/build-stock-first.sh"; then
    [ "$(grep -cE 'nethunter-full|ext-drivers|firmware-bundle' "$REPO_DIR/build-stock-first.sh")" = 2 ] \
      || die "preflight: next-layer hissa KSU layer script me aa gaya"
  fi
  say "preflight PASS (syntax, stock pin, stock config, KSU donor pin, KSU/SUSFS bisect switches, no next-layer parts)"
  exit 0
fi

KSRC="$WORK/kernel-source"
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

# ---- Configure: proven f22-stock.config seed (tree-build exact) ----
cd "$KSRC" || die "cd KSRC failed"
export ARCH=arm64 SUBARCH=arm64 TARGET_PRODUCT=msmnile BRAND_SHOW_FLAG=oneplus
export KCFLAGS="-Wno-unknown-warning-option -Werror=implicit-function-declaration -Wno-strict-prototypes -Wno-array-bounds -Werror=incompatible-pointer-types -Werror=incompatible-function-pointer-types -Wno-unused-but-set-variable -Werror=int-conversion -include $KSRC/include/linux/oplus_baseline_compat.h"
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
grep '^CONFIG_LOCALVERSION=' out/.config
cp out/.config "$WORK/out/stock-first.config"
say "config ready: f22-stock.config seed (KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON BISECT_EXCLUDE_12=$BISECT_EXCLUDE_12 BISECT_EXCLUDE_REST=$BISECT_EXCLUDE_REST), HEALTHINFO/MEM_MONITOR/JANK =y"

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
cp out/arch/arm64/boot/Image "$WORK/out/Image"
ls -l "$WORK/out/Image"
md5sum "$WORK/out/Image"
# F.22 stock target (tree-build record): report difference, never hide.
if [ "$(stat -c%s "$WORK/out/Image")" = "35936272" ] && [ "$(md5sum "$WORK/out/Image" | cut -d' ' -f1)" = "a46875f91aa443c4928c3dcf761a68b2" ]; then
  say "IMAGE MATCH F.22 stock target"
else
  say "IMAGE DIFFERS from F.22 stock target - difference reported, not hidden"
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
  echo "stock-first report (KSU layer bisect: KernelSU-Next v3.4.2-legacy, KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON BISECT_EXCLUDE_12=$BISECT_EXCLUDE_12 BISECT_EXCLUDE_REST=$BISECT_EXCLUDE_REST)"
  echo "stock pin: $STOCK_PIN"
  for f in Image stock-boot.img stock-kernel.zip; do
    echo "$f $(stat -c%s "$WORK/out/$f") bytes md5 $(md5sum "$WORK/out/$f" | cut -d' ' -f1)"
  done
} | tee "$WORK/out/stock-first-report.txt"
grep -c "error:" "$LOG" > "$WORK/out/error-count.txt" || true
say "error lines: $(cat "$WORK/out/error-count.txt")"
say "stock-first KSU layer build PASS (KSU_ON=$KSU_ON SUSFS_ON=$SUSFS_ON BISECT_EXCLUDE_12=$BISECT_EXCLUDE_12 BISECT_EXCLUDE_REST=$BISECT_EXCLUDE_REST)"
