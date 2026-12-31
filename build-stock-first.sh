#!/usr/bin/env bash
# Stock-first layer (Sir order 2027-01-01): build the COMPLETE stock
# F.22 kernel tree exactly the proven tree-build way, nothing on top.
# No NetHunter config, no patches, no tweaks, no overlays, no donor
# fetches. Purpose: prove plain stock from this repo first (no
# internal-problem popup, Wi-Fi working), then add NetHunter features
# layer by layer on this branch.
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

# PREFLIGHT: seconds me error pakdo, download/compile se pehle.
if [ "${PREFLIGHT_ONLY:-0}" = 1 ]; then
  bash -n "$REPO_DIR/build-stock-first.sh" || die "preflight: script syntax"
  grep -q 'STOCK_PIN="b9c6018f65b3e89374ad2d9e3027824cd69140da"' "$REPO_DIR/build-stock-first.sh" || die "preflight: stock pin missing"
  grep -q "android_kernel_oneplus_sm8150" "$REPO_DIR/build-stock-first.sh" || die "preflight: stock repo missing"
  grep -q "f22-stock.config" "$REPO_DIR/build-stock-first.sh" || die "preflight: stock config seed missing"
  grep -q "MODULE_SIG_FORCE is not set" "$REPO_DIR/build-stock-first.sh" || die "preflight: MODULE_SIG_FORCE off missing"
  # Khaali stock ka saboot: NetHunter hisse script me hone hi nahi chahiye.
  if grep -qE "nethunter-full|apply_patch|ksun17|ext-drivers|firmware-bundle" "$REPO_DIR/build-stock-first.sh"; then
    # sirf is preflight guard wali line khud mile to theek, asal istemal nahi
    [ "$(grep -cE 'nethunter-full|apply_patch|ksun17|ext-drivers|firmware-bundle' "$REPO_DIR/build-stock-first.sh")" = 2 ] \
      || die "preflight: NetHunter hissa stock-first script me aa gaya"
  fi
  say "preflight PASS (syntax, stock pin, stock config, no NetHunter parts)"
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

# ---- Configure: proven f22-stock.config seed (tree-build exact) ----
cd "$KSRC" || die "cd KSRC failed"
export ARCH=arm64 SUBARCH=arm64 TARGET_PRODUCT=msmnile BRAND_SHOW_FLAG=oneplus
export KCFLAGS="-Wno-unknown-warning-option -Wno-implicit-function-declaration -Wno-strict-prototypes -Wno-array-bounds -Wno-incompatible-pointer-types -Wno-incompatible-function-pointer-types -Wno-unused-but-set-variable -Wno-int-conversion -include $KSRC/include/linux/oplus_baseline_compat.h"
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
export PATH="$CLANG_DIR/bin:$GCC_DIR/bin:$PATH"
make O=out olddefconfig || die "olddefconfig failed"
if grep -q '^CONFIG_MODULE_SIG_FORCE=y' out/.config; then die "MODULE_SIG_FORCE came back ON after olddefconfig"; fi
for cfg in CONFIG_OPLUS_COMMON_SOFT CONFIG_OPLUS_HANS CONFIG_OPLUS_DEVICE_IFNO CONFIG_OPLUS_MOTOR CONFIG_OPLUS_HEALTHINFO CONFIG_OPLUS_MEM_MONITOR CONFIG_OPLUS_JANK_INFO; do
  grep -q "^$cfg=y" out/.config || die "$cfg missing after olddefconfig"
done
grep '^CONFIG_LOCALVERSION=' out/.config
cp out/.config "$WORK/out/stock-first.config"
say "config ready: f22-stock.config seed, HEALTHINFO/MEM_MONITOR/JANK =y"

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
  echo "stock-first report"
  echo "stock pin: $STOCK_PIN"
  for f in Image stock-boot.img stock-kernel.zip; do
    echo "$f $(stat -c%s "$WORK/out/$f") bytes md5 $(md5sum "$WORK/out/$f" | cut -d' ' -f1)"
  done
} | tee "$WORK/out/stock-first-report.txt"
grep -c "error:" "$LOG" > "$WORK/out/error-count.txt" || true
say "error lines: $(cat "$WORK/out/error-count.txt")"
say "stock-first build PASS"
