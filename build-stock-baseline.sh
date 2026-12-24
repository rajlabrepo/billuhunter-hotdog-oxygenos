#!/usr/bin/env bash
# Stock baseline build - pure stock proof, no modifications.
# Sir approved 2026-12-24 after both-Muse analysis and agreement.
set -uo pipefail
WORK="${WORK:-$HOME/nethunter-oxygenos-baseline}"
mkdir -p "$WORK/out"
LOG="$WORK/out/baseline-build.log"
exec > >(tee -a "$LOG") 2>&1
say() { echo "[baseline] $*"; }
die() { echo "[baseline] ERROR: $*" >&2; exit 1; }

PIN="180d787684d5965be5145bcfbf666ed427b4ea18"
KSRC="$WORK/kernel-source"
TC="$WORK/toolchain"
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"

# ---- pinned toolchain from draft bundle ----
if [ ! -x "$TC/usr/lib/llvm-18/bin/clang" ]; then
  say "fetching pinned toolchain bundle"
  [ -n "$TOKEN" ] || die "no GH_TOKEN for draft toolchain bundle"
  DEBDIR="$WORK/toolchain-debs"; mkdir -p "$DEBDIR" "$TC"
  BUNDLE="$WORK/toolchain-clang18-gcc13-debs.tar"
  ASSET_ID=$(curl -fsSL -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases?per_page=100" \
    | python3 -c '
import json,sys
for rel in json.load(sys.stdin):
    if rel.get("tag_name")=="toolchain-clang18-gcc13":
        for a in rel.get("assets",[]):
            if a.get("name")=="toolchain-clang18-gcc13-debs.tar":
                print(a["id"]); raise SystemExit
raise SystemExit(1)') || die "toolchain bundle asset not found"
  curl -fL --retry 3 -H "Authorization: Bearer $TOKEN" -H "Accept: application/octet-stream" \
    -o "$BUNDLE" "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases/assets/$ASSET_ID" \
    || die "toolchain bundle download failed"
  echo "2f2793742c7d1d51af33b106005d70b29cbd33ab5ec5380b0c0e31df58bde3f7  $BUNDLE" | sha256sum -c - \
    || die "toolchain bundle SHA256 mismatch"
  tar --wildcards --no-same-owner -xf "$BUNDLE" -C "$DEBDIR" '*.deb' || die "toolchain bundle extract failed"
  for d in "$DEBDIR"/*.deb; do dpkg-deb -x "$d" "$TC" || die "dpkg-deb extract failed: $d"; done
fi
export LD_LIBRARY_PATH="$TC/usr/lib/x86_64-linux-gnu:$TC/usr/lib/llvm-18/lib"
"$TC/usr/lib/llvm-18/bin/clang" --version | head -1 | grep -q "clang version 18.1.3" || die "clang version gate failed"
"$TC/usr/lib/llvm-18/bin/ld.lld" --version | head -1 | grep -q "LLD 18.1.3" || die "lld version gate failed"
"$TC/usr/bin/aarch64-linux-gnu-gcc" --version | head -1 | grep -q "13.3.0" || die "gcc version gate failed"
say "toolchain verified: clang/LLD 18.1.3, gcc 13.3.0"

# ---- pristine kernel source: bundle first, clone fallback ----
if [ ! -f "$KSRC/Makefile" ]; then
  BUNDLE_OK=0
  if [ -n "$TOKEN" ]; then
    ASSET_ID=$(curl -fsSL -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases?per_page=100" \
      | python3 -c '
import json,sys
for rel in json.load(sys.stdin):
    if rel.get("tag_name")=="kernel-source-180d7876":
        for a in rel.get("assets",[]):
            if a.get("name")=="kernel-source-180d7876.tar.xz":
                print(a["id"]); raise SystemExit
raise SystemExit(1)' 2>/dev/null) && {
      say "downloading pristine source bundle from draft release"
      if curl -fL --retry 3 -H "Authorization: Bearer $TOKEN" -H "Accept: application/octet-stream" \
          -o "$WORK/kernel-source-180d7876.tar.xz" \
          "https://api.github.com/repos/rajlabrepo/billuhunter-hotdog-oxygenos/releases/assets/$ASSET_ID"; then
        sha256sum "$WORK/kernel-source-180d7876.tar.xz"
        mkdir -p "$WORK/src-extract"
        tar -xJf "$WORK/kernel-source-180d7876.tar.xz" -C "$WORK/src-extract" && BUNDLE_OK=1
        [ "$BUNDLE_OK" = 1 ] && mv "$WORK/src-extract/ksrc" "$KSRC"
      fi
    }
  fi
  if [ "$BUNDLE_OK" != 1 ]; then
    say "source bundle not available - clone fallback at pin $PIN"
    rm -rf "$KSRC"
    git clone --depth=1 --single-branch --branch oneplus/sm8150_s_12.1_op7pro \
      https://github.com/OnePlusOSS/android_kernel_oneplus_sm8150.git "$KSRC" || die "source clone failed"
    cd "$KSRC"
    git fetch --depth=1 origin "$PIN" || die "pin fetch failed"
    git checkout "$PIN" || die "pin checkout failed"
    # Save pristine bundle for next runs (heavy resource on GitHub)
    if [ -n "$TOKEN" ] && command -v gh >/dev/null; then
      say "creating pristine source bundle for draft release"
      rm -rf "$KSRC/.git"
      (cd "$WORK" && mv kernel-source ksrc && tar -cJf kernel-source-180d7876.tar.xz ksrc && mv ksrc kernel-source)
      sha256sum "$WORK/kernel-source-180d7876.tar.xz" | tee "$WORK/out/source-bundle.sha256"
      gh release view kernel-source-180d7876 --repo rajlabrepo/billuhunter-hotdog-oxygenos >/dev/null 2>&1 \
        || gh release create kernel-source-180d7876 --repo rajlabrepo/billuhunter-hotdog-oxygenos \
             --draft --title "Kernel source 180d7876 (pristine)" \
             --notes "Pristine OnePlusOSS pin 180d787684d5965be5145bcfbf666ed427b4ea18" || true
      gh release upload kernel-source-180d7876 "$WORK/kernel-source-180d7876.tar.xz" \
        --repo rajlabrepo/billuhunter-hotdog-oxygenos --clobber || say "bundle upload failed (non-fatal)"
    fi
  fi
fi
[ -f "$KSRC/arch/arm64/configs/vendor/sm8150-perf_defconfig" ] || die "stock defconfig missing"
say "source ready, stock defconfig present"

# ---- pure stock build ----
cd "$KSRC"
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
export ARCH=arm64
export PATH="$TC/usr/lib/llvm-18/bin:$TC/usr/bin:$PATH"
unset KCFLAGS
make O="$WORK/out-obj" vendor/sm8150-perf_defconfig || die "defconfig failed"
say "defconfig done, building with make -k (all errors in one run)"
set +e
make -k -j"$(nproc)" O="$WORK/out-obj" \
  CC="$TC/usr/lib/llvm-18/bin/clang" \
  LD="$TC/usr/lib/llvm-18/bin/ld.lld" \
  AR="$TC/usr/lib/llvm-18/bin/llvm-ar" \
  NM="$TC/usr/lib/llvm-18/bin/llvm-nm" \
  OBJCOPY="$TC/usr/lib/llvm-18/bin/llvm-objcopy" \
  OBJDUMP="$TC/usr/lib/llvm-18/bin/llvm-objdump" \
  STRIP="$TC/usr/lib/llvm-18/bin/llvm-strip" \
  CROSS_COMPILE="$TC/usr/bin/aarch64-linux-gnu-" \
  CROSS_COMPILE_ARM32="$TC/usr/bin/arm-linux-gnueabi-" \
  CLANG_TRIPLE=aarch64-linux-gnu-
RC=$?
set -e
say "make exit code: $RC"
cp "$WORK/out-obj/.config" "$WORK/out/baseline.config" 2>/dev/null || true
cat "$WORK/out-obj/include/config/kernel.release" > "$WORK/out/utsrelease.txt" 2>/dev/null || true
find "$WORK/out-obj" -name '*.ko' | wc -l > "$WORK/out/module-count.txt" || true
for img in Image Image.gz Image.gz-dtb; do
  if [ -f "$WORK/out-obj/arch/arm64/boot/$img" ]; then
    cp "$WORK/out-obj/arch/arm64/boot/$img" "$WORK/out/"
    say "OUTPUT: $img $(stat -c%s "$WORK/out/$img") bytes"
  else
    say "OUTPUT MISSING: $img"
  fi
done
grep -c "error:" "$LOG" > "$WORK/out/error-count.txt" || true
say "error lines in log: $(cat "$WORK/out/error-count.txt")"
command -v ccache >/dev/null && ccache -s || true
exit $RC
