#!/bin/bash
# ============================================================================
# BilluHunter NetHunter Kernel - One-Shot Auto Build
# Device : OnePlus 7T Pro (hotdog), OxygenOS 12.1 F.22 (kernel 4.14.180) - SEPARATE BUILD LINE, NOT crDroid
# Author : Billumia
#
# Reproduces the proven Build 1 -> Build 11 kernel set end to end:
#   source clone -> KernelSU-Next + SuSFS port -> kernel tweak patches ->
#   config (defconfig + oplus + NetHunter fragment) -> kernel + modules ->
#   patched QCACLD-3.0 WLAN -> external drivers -> strip + sign ->
#   firmware -> AnyKernel3 zip + Magisk module zip + ready boot image.
#
# Every stage is proven by a record in the project archive; see MANIFEST.md
# in this folder for the per-component record map, and GAPS.md for the
# parts that are documented as not fully reproducible.
#
# Usage:
#   ./build-all.sh [--work DIR] [--jobs N] [--skip-ext] [--skip-qcacld]
# Environment:
#   TOOLCHAIN_DIR  Optional override for the pinned toolchain tree.
#                  Default: $WORK/toolchain. The build ONLY uses the
#                  exact proven toolchain (Ubuntu clang 18.1.3, LLD
#                  18.1.3, aarch64 gcc 13.3.0). If that tree is missing
#                  the script downloads those exact Ubuntu 24.04
#                  packages itself and extracts them there. It never
#                  falls back to the system compiler: a different
#                  version stops the build with a clear error. (A
#                  newer system clang once turned a CIFS loop into a
#                  wcslen call the kernel does not provide, and the
#                  vmlinux link died - that is why this is pinned.)
# Bundled in this package (no download, no clone for these):
#   firmware-bundle.tar.xz  all 417 proven firmware files
#   ext-drivers.tar.xz      rtl8812au, rtl8192eu, rtl8188fu,
#                           usb-can-2-module, can-isotp, i2c-ch341-usb,
#                           spi-ch341-usb sources (pinned, see
#                           EXT-CREDIT.txt in bundle)
#   vendor-drivers.tar.xz   patched QCACLD-3.0 + qca-wifi-host-cmn +
#                           fw-api + rtl8188eus + mt76 + rtw88 sources
#                           (V0lk3n - see VENDOR-CREDIT.txt in bundle)
# Live log: the full build log streams live to the terminal on one
# screen (simple `bash build-all.sh`, no tmux/split needed) and is
# saved to the log file at the same time. No heartbeat lines.
#
#   BOOT_BASE      Base boot.img whose ramdisk/DTB are reused for the
#                  ready boot image (default: first boot*.img found in
#                  $WORK, else the script stops at that stage with a note).
# ============================================================================
set -e
set -o pipefail
# --- OxygenOS safety gates (added 2026-12-24, build NOT authorised yet) ---
# 1) Exact F.22 source commit must be pinned by Sir/Muse after verification.
# 2) OOS stock boot-base.img must be supplied separately (crDroid base removed).
# 3) Patches/QCACLD/toolchain must pass dry-run on OOS tree first.
# Source pin (Sir decision 2026-12-24): H.40 commit pinned below.
# NOTE: this is NOT the exact F.22 source (no F.22 commit exists in
# OnePlusOSS); it is the newest/closest common sm8150 source.
# Boot-base safety stop: no OOS stock boot-base = no build.
if [ -z "${BOOT_BASE:-}" ] || [ ! -f "${BOOT_BASE:-}" ]; then
  echo "[STOP] BOOT_BASE (OxygenOS stock boot image) not supplied. No build started."
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$HOME/nethunter-oxygenos-build"
JOBS=4
SKIP_EXT=0
SKIP_QCACLD=0
while [ $# -gt 0 ]; do
  case "$1" in
    --work) WORK="$2"; shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    --skip-ext) SKIP_EXT=1; shift ;;
    --skip-qcacld) SKIP_QCACLD=1; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

KSRC="$WORK/kernel-source"          # crDroid 16.0 tree (+ port + patches)
KOUT="$WORK/out"                    # main kernel/module build output
KSUN17="$WORK/ksun17-tree"          # crDroid 17.0 worktree (KSU/SuSFS donor)
NH_SRC="$WORK/kernel-nh"            # tree copy for patched QCACLD build
NH_OUT="$WORK/out-nh"               # QCACLD build output
EXT="$WORK/ext-src"                 # external driver sources
VENDOR="$WORK/vendor-drivers"      # bundled vendor drivers (extracted)
DIST="$WORK/dist"                   # final deliverables
RAW="$DIST/raw"                     # raw Image / dtbo / modules
MODSTAGE="$WORK/modstage"           # stripped + signed modules
LOGDIR="$WORK/logs"
LOG="$LOGDIR/build-$(date +%Y%m%d-%H%M%S).log"

KERNEL_REPO="https://github.com/OnePlusOSS/android_kernel_oneplus_sm8150"
KERNEL_BRANCH="oneplus/sm8150_s_12.1_op7pro"
# Pinned source commit: the exact tree BUILD-11 (the proven working
# kernel) and the stock boot base were built from. Branch HEAD moves;
# the 2026-12-12 GitHub build cloned a newer HEAD and the resulting
# boot image crashed into Qualcomm 900E on test-boot (2026-12-22).
KERNEL_COMMIT="180d787684d5965be5145bcfbf666ed427b4ea18"  # H.40 sync, NOT exact F.22 source; closest newest common sm8150 source (Sir decision 2026-12-24)
KSUN_BRANCH="17.0"
KSUN_REPO="https://github.com/crdroidandroid/android_kernel_oneplus_sm8150"
KSUN_COMMIT="cce8928f52163f1f187968b32f622047eb122c6a"  # crDroid 17.0 donor pin (2026-12-24)

mkdir -p "$WORK" "$DIST" "$RAW" "$MODSTAGE" "$EXT" "$LOGDIR"
# Timestamped log per run; build-all.log always points at the latest run.
ln -sfn "$LOG" "$WORK/build-all.log"
# Full live log on one screen + saved to file, SIGPIPE-safe:
# the build itself writes straight to the log file (no tee, no pipe -
# a tee in a process-substitution pipe can take the whole build down
# with SIGPIPE if it dies first, seen in the VM test run, exit 141).
# A background `tail -F` follower streams that file to the terminal,
# so every compile line is visible live with plain `bash build-all.sh`
# (no tmux/split needed). If the follower dies, the build is unaffected
# because its stdout is a regular file, never a pipe.
exec 3>&1
: > "$LOG"
# If the user already follows the log themselves (e.g. tmux split
# screen with `tail -F build-all.log`), do NOT start a second
# follower - every line, including BUILD COMPLETE, would print
# twice on screen (seen 2026-12-12). LOG_TAIL=0 forces it off.
LOG_TAIL_PID=""
if [ "${LOG_TAIL:-1}" != "0" ] && ! pgrep -f "tail.*build-all\.log" >/dev/null 2>&1; then
  tail -n +1 -F "$LOG" >&3 2>/dev/null &
  LOG_TAIL_PID=$!
fi
# On exit, give the follower a moment to flush the last lines, then stop it.
trap 'sleep 1; [ -n "$LOG_TAIL_PID" ] && kill "$LOG_TAIL_PID" 2>/dev/null || true' EXIT
exec >> "$LOG" 2>&1

say()   { echo "$*"; }
BUILD_START=$SECONDS
# Estimated minutes per stage 0..12 (for progress % + remaining estimate)
STAGE_EST="1 5 2 2 2 1 45 10 15 2 1 2 1"
stage() {
  local num="${1%% *}" done_est=0 total_est=0 i=0 e pct remain elapsed
  for e in $STAGE_EST; do
    total_est=$((total_est+e))
    [ "$i" -lt "$num" ] 2>/dev/null && done_est=$((done_est+e))
    i=$((i+1))
  done
  pct=$((done_est*100/total_est))
  remain=$((total_est-done_est))
  elapsed=$(((SECONDS-BUILD_START)/60))
  say ""
  say "============================================================"
  say "== STAGE: $*"
  say "###STAGE $num/12 $*###"
  printf "%s\n" "$*" > "$WORK/stage.txt" 2>/dev/null || true
  say "== Progress: ~$pct% (estimate) - stage $num of 12, elapsed ${elapsed}m, remaining ~${remain}m (estimate)"
  say "============================================================"
}
note()  { say "[note] $*"; }
die()   { say "[FATAL] $*"; exit 1; }

# Run a long command in the foreground; its own output streams live
# to the terminal (via the log follower) and into the log file.
# No heartbeat/progress lines.
run_live() { # run_live <label> <cmd...>
  local label="$1"; shift
  echo "$label"
  "$@"
}

# Package self-check: fail in the first seconds with a clear message
# if anything the build needs is missing from this package, instead
# of dying deep inside a stage. (A previous package shipped without
# assets/ and only failed at Stage 3 - this check exists because of
# that.)
preflight() {
  local missing=0 item
  for item in assets/poll_state.c assets/ucan.c assets/wake_gestures.c               assets/wake_gestures.h ak3-template pack-skeleton               backend-list.txt firmware-list.txt nethunter-full.config               firmware-bundle.tar.xz vendor-drivers.tar.xz ext-drivers.tar.xz; do
    if [ ! -e "$SCRIPT_DIR/$item" ]; then
      echo "[FATAL] package is incomplete: missing $item"; missing=1
    fi
  done
  local npatch
  npatch=$(ls "$SCRIPT_DIR"/patches/*.patch 2>/dev/null | wc -l)
  if [ "$npatch" -lt 43 ]; then
    echo "[FATAL] package is incomplete: only $npatch patches found (expected 43)"; missing=1
  fi
  [ "$missing" = "0" ] || die "incomplete package - re-extract the full zip and retry"
  say "package self-check passed: assets, 43 patches, firmware bundle, vendor driver bundle, external driver bundle present"
}

# Environment preflight: fail early with a clear message instead of
# dying deep inside a long stage.
preflight_env() {
  local free_gb ram_gb
  free_gb=$(df -Pk "$WORK" | awk 'NR==2 {print int($4/1048576)}')
  ram_gb=$(awk '/MemTotal/ {print int($2/1048576)}' /proc/meminfo)
  say "preflight: disk free ${free_gb} GB, RAM ${ram_gb} GB, cores $(nproc)"
  [ "$free_gb" -ge 20 ] || die "not enough disk space: ${free_gb} GB free, need at least 20 GB free in $WORK - free some space and retry"
  [ "$free_gb" -ge 30 ] || note "disk space is tight (${free_gb} GB free, 30 GB recommended)"
  [ "$ram_gb" -ge 4 ] || die "not enough RAM: ${ram_gb} GB, need at least 4 GB (7 GB recommended)"
  [ "$ram_gb" -ge 6 ] || note "RAM is low (${ram_gb} GB, 7 GB recommended) - build will be slower"
  if [ -n "${BOOT_BASE:-}" ] && [ -f "${BOOT_BASE:-}" ]; then
    say "preflight: base boot image found: $BOOT_BASE"
  elif ls "$WORK"/boot*.img >/dev/null 2>&1; then
    say "preflight: base boot image found in work folder"
  else
    note "preflight: no base boot image found - kernel zip and module zip will still build, ready boot image will be skipped (place your ROM stock boot image in $WORK or set BOOT_BASE)"
  fi
  local missing_tools="" tool
  for tool in git zip unzip openssl python3 cpio bc flex bison perl make tar xz curl dpkg-deb; do
    command -v "$tool" >/dev/null 2>&1 || missing_tools="$missing_tools $tool"
  done
  [ -z "$missing_tools" ] || die "missing host build tools:$missing_tools - install them first (Debian/Kali/Ubuntu: sudo apt install$missing_tools) and retry"
  say "preflight: host build tools present"
  local need_net=0
  tc_exact 2>/dev/null || need_net=1
  [ -d "$KSRC/.git" ] || need_net=1
  if curl -fsI --connect-timeout 15 --max-time 20 https://github.com >/dev/null 2>&1; then
    say "preflight: network reachable"
  elif [ "$need_net" = "1" ]; then
    die "network not reachable (github.com) and downloads are still needed (toolchain/kernel source) - connect to the internet and retry"
  else
    note "preflight: network not reachable, but toolchain and source are already present - continuing offline"
  fi
}

# ---------------------------------------------------------------- toolchain
# PINNED TOOLCHAIN - no system compiler, ever. Default location is
# $WORK/toolchain; TOOLCHAIN_DIR only overrides the location, not the
# versions. Exact proven set (Ubuntu 24.04): clang 18.1.3, LLD 18.1.3,
# aarch64-linux-gnu-gcc 13.3.0, arm-linux-gnueabi-gcc 13.3.0.
TC="${TOOLCHAIN_DIR:-$WORK/toolchain}"
tc_exact() { # true only if $TC holds the exact pinned versions
  [ -x "$TC/usr/lib/llvm-18/bin/clang" ] || return 1
  [ -x "$TC/usr/lib/llvm-18/bin/ld.lld" ] || return 1
  [ -x "$TC/usr/bin/aarch64-linux-gnu-gcc" ] || return 1
  [ -x "$TC/usr/bin/arm-linux-gnueabi-gcc" ] || return 1
  # Exact version gate. On mismatch, print what each binary actually
  # reported (including loader errors, e.g. a too-old host glibc) so
  # the failure is diagnosable from the log alone.
  local out
  out=$(LD_LIBRARY_PATH="$TC/usr/lib/x86_64-linux-gnu:$TC/usr/lib/llvm-18/lib" \
    "$TC/usr/lib/llvm-18/bin/clang" --version 2>&1 | head -1)
  echo "$out" | grep -q "clang version 18.1.3" || {
    echo "toolchain check: clang reported: ${out:-<no output>}" >&2; return 1; }
  out=$(LD_LIBRARY_PATH="$TC/usr/lib/x86_64-linux-gnu:$TC/usr/lib/llvm-18/lib" \
    "$TC/usr/lib/llvm-18/bin/ld.lld" --version 2>&1 | head -1)
  echo "$out" | grep -q "LLD 18.1.3" || {
    echo "toolchain check: ld.lld reported: ${out:-<no output>}" >&2; return 1; }
  out=$(LD_LIBRARY_PATH="$TC/usr/lib/x86_64-linux-gnu" \
    "$TC/usr/bin/aarch64-linux-gnu-gcc" --version 2>&1 | head -1)
  echo "$out" | grep -q "13.3.0" || {
    echo "toolchain check: aarch64 gcc reported: ${out:-<no output>}" >&2; return 1; }
  return 0
}
preflight
preflight_env

fetch_toolchain_bundle() {
  # Preferred source: the pinned .deb set stored as a bundle in our own
  # GitHub DRAFT release (tag toolchain-clang18-gcc13). Ubuntu pool file
  # names change over time (2026-12-22: 6 of 28 packages 404'd), the
  # draft asset never moves. Draft assets are not public: download goes
  # through the GitHub API with GH_TOKEN/GITHUB_TOKEN (present in
  # GitHub Actions; locally export GH_TOKEN to use this path). Any
  # failure here falls back to the Ubuntu pool download below - the
  # per-package SHA256 checks and the exact-version gate run either way.
  local debdir="$1"
  local token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  local repo="${TOOLCHAIN_BUNDLE_REPO:-rajlabrepo/billuhunter-hotdog-build}"
  local tag="toolchain-clang18-gcc13"
  local asset="toolchain-clang18-gcc13-debs.tar"
  local bundle_sha="2f2793742c7d1d51af33b106005d70b29cbd33ab5ec5380b0c0e31df58bde3f7"
  local bundle="$WORK/$asset"
  if [ -f "$bundle" ] && echo "$bundle_sha  $bundle" | sha256sum -c - >/dev/null 2>&1; then
    say "toolchain bundle already present and SHA256-verified: $asset"
  else
    [ -n "$token" ] || { note "no GH_TOKEN/GITHUB_TOKEN - toolchain bundle (draft) skipped, using Ubuntu pool"; return 1; }
    command -v python3 >/dev/null || { note "python3 missing - toolchain bundle skipped, using Ubuntu pool"; return 1; }
    say "downloading pinned toolchain bundle from GitHub draft release $tag"
    local asset_id
    asset_id=$(curl -fsSL --connect-timeout 30 \
      -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/$repo/releases?per_page=100" \
      | python3 -c '
import json, sys
tag, asset = sys.argv[1], sys.argv[2]
for rel in json.load(sys.stdin):
    if rel.get("tag_name") == tag:
        for a in rel.get("assets", []):
            if a.get("name") == asset:
                print(a["id"]); raise SystemExit
raise SystemExit(1)
' "$tag" "$asset") || { note "toolchain bundle asset not found via API - using Ubuntu pool"; return 1; }
    curl -fL --retry 3 --connect-timeout 30 \
      -H "Authorization: Bearer $token" \
      -H "Accept: application/octet-stream" \
      -o "$bundle.part" \
      "https://api.github.com/repos/$repo/releases/assets/$asset_id" \
      || { note "toolchain bundle download failed - using Ubuntu pool"; rm -f "$bundle.part"; return 1; }
    mv "$bundle.part" "$bundle"
    echo "$bundle_sha  $bundle" | sha256sum -c - >/dev/null \
      || { note "toolchain bundle SHA256 mismatch - discarding, using Ubuntu pool"; rm -f "$bundle"; return 1; }
    say "toolchain bundle SHA256 verified: $asset"
  fi
  tar --wildcards --no-same-owner -xf "$bundle" -C "$debdir" '*.deb' \
    || { note "toolchain bundle extract failed - using Ubuntu pool"; return 1; }
  say "toolchain bundle extracted: $(ls "$debdir"/*.deb 2>/dev/null | wc -l) packages in $debdir"
  return 0
}

fetch_pinned_toolchain() {
  # Download the exact pinned Ubuntu 24.04 (noble) .deb packages
  # directly and extract them into $TC. Direct file download is
  # used instead of apt: no huge package-list download, every file
  # is version-pinned and SHA256-verified, and progress is visible
  # per package. The exact version gate in tc_exact() runs right
  # after extraction and stops the build if the result is not the
  # pinned set (clang 18.1.3 + LLD 18.1.3 + gcc 13.3.0).
  local debdir="$WORK/toolchain-debs"
  command -v curl >/dev/null || die "pinned toolchain missing and curl not found to download it"
  command -v dpkg-deb >/dev/null || die "pinned toolchain missing and dpkg-deb not found to extract it"
  mkdir -p "$debdir" "$TC"
  say "pinned toolchain not found at $TC - fetching exact pinned packages"
  # Draft bundle first; the per-package loop below then only verifies
  # SHA256 of the bundled files. On any bundle failure the loop
  # downloads the same pinned files from the Ubuntu pool instead.
  fetch_toolchain_bundle "$debdir" || true
  local base="https://archive.ubuntu.com/ubuntu"
  local entry file sha n=0 total=28
  entry="pool/main/b/binutils/binutils-aarch64-linux-gnu_2.42-4ubuntu2.12_amd64.deb 422e040beeb38c2f1dd6beaa0b22eed85e16aa7b2fe85d81961a04f1c3f0451c"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-defaults/cpp-aarch64-linux-gnu_13.2.0-7ubuntu1_amd64.deb 2a56cc0ab879a5751c9b517f228ca0a532447812bf80745f65df4b2f91163b1e"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-defaults/gcc-aarch64-linux-gnu_13.2.0-7ubuntu1_amd64.deb 4e6c8886c95e5dc4a96e092e5431bbd3c1a2a265cd388a65599fe8d15fbe712a"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/c/cross-toolchain-base/libc6-dev-arm64-cross_2.39-0ubuntu8cross1_all.deb 04c6956de42669a53e620ad04a32475ea0bd4325808c227bf5ba52498f0d3f90"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-13-cross/libgcc-13-dev-arm64-cross_13.3.0-6ubuntu2~24.04.2cross1_all.deb e580b964106811c952a0fe39401b36518ca4e651a0306b8d8a9e48cfeb5abc2c"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/c/cross-toolchain-base/linux-libc-dev-arm64-cross_6.8.0-25.25cross1_all.deb 6a5a00b8ba8de66862e05493def87a5cbbb23b949601e45a5e3cbde56505cb6b"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/b/binutils/binutils-arm-linux-gnueabi_2.42-4ubuntu2.12_amd64.deb 6e3b4375a70b20346daafc413fcd1d3952d31bcfc2a9d5fca0e4b0e25edd4be1"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-13-cross-ports/cpp-13-arm-linux-gnueabi_13.3.0-6ubuntu2~24.04cross1_amd64.deb 6e81cc7bcbf70d88bbb517eabb677aeee6f67f5595e2461f896febf2a3251cae"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-defaults-ports/cpp-arm-linux-gnueabi_13.2.1-2ubuntu1_amd64.deb a0b26d76b407d4d3263626bfc91cee3edde7ffb9032032b51fd268c4320546ee"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-13-cross-ports/gcc-13-arm-linux-gnueabi_13.3.0-6ubuntu2~24.04cross1_amd64.deb 33ca228e742a407e2218e94cf35a0054d1122874bf67a61bddba6e515a35bb5d"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-13-cross-ports/gcc-13-arm-linux-gnueabi-base_13.3.0-6ubuntu2~24.04cross1_amd64.deb ee7a81ce7f0369dc98cfcac64e558f589b44fb64a69c2e30f4aa531f53708674"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-defaults-ports/gcc-arm-linux-gnueabi_13.2.1-2ubuntu1_amd64.deb cbf67de4d174e49796529a162ed5c0da964073413cd30ce28ef38748b9901cbc"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/c/cross-toolchain-base/libc6-dev-armel-cross_2.39-0ubuntu8cross1_all.deb 15b70523530a360ce28219256bf2b2a49a981de50f98956635281026d5b21eb8"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/g/gcc-13-cross-ports/libgcc-13-dev-armel-cross_13.3.0-6ubuntu2~24.04cross1_all.deb 1032f785493740bbc7f308380b515a34a8cee770eac05524610c93372aa78b06"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/c/cross-toolchain-base/linux-libc-dev-armel-cross_6.8.0-25.25cross1_all.deb 96d7da58f98fe9a8850a97fca0482f8f97285cf316926e64c6f8b807cc6744d2"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-13-cross/cpp-13-aarch64-linux-gnu_13.3.0-6ubuntu2~24.04.2cross1_amd64.deb 9b9ad9e6c16bf1953f4ceca32f7dfbeaa648db8fa8fcfffe3eb0ace86c9fa6ad"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-13-cross/gcc-13-aarch64-linux-gnu_13.3.0-6ubuntu2~24.04.2cross1_amd64.deb afc0bbc0b4e9bd214934d380b9d2028ecf2888fd976ad7c06bbe9b1f4be08de3"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/g/gcc-13-cross/gcc-13-aarch64-linux-gnu-base_13.3.0-6ubuntu2~24.04.2cross1_amd64.deb eca34c45e892de3088936b406a1e23d04ad80e5fc93632a186449a4619dedb5d"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/l/llvm-toolchain-18/libclang-cpp18_18.1.3-1ubuntu1_amd64.deb e91eda104813ee0468d145d010a4a4e142401f3f17f9a65596c66d416298d018"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/l/llvm-toolchain-18/libclang1-18_18.1.3-1ubuntu1_amd64.deb 1ed67106d743ab4f12db2726c5fc11c436c5e1fba613e9f1006bf3fa05cc69bd"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/main/l/llvm-toolchain-18/libllvm18_18.1.3-1ubuntu1_amd64.deb af6197096ce3b89aab86de59f01c1b5feb008b2ae1514a03906c0664edb8b0b1"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/clang-18_18.1.3-1ubuntu1_amd64.deb 628b16701014ef7ad648380b20ea74b90dd543857f933b3e34d2fc042783de25"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/libclang-common-18-dev_18.1.3-1ubuntu1_amd64.deb d41631bb752815a8196261d1030c096591c59678c8adfbf2e6a740a691b49e80"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/libclang-rt-18-dev_18.1.3-1ubuntu1_amd64.deb 82d5d27d12c0abdf4cefbafa6044e7544a4cbbbec9c04784f5ce326979842b2b"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/lld-18_18.1.3-1ubuntu1_amd64.deb c574594d714bf445f4c2323fa99374c05b79be09a3899edbf9d4b7265c9ccc57"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/llvm-18_18.1.3-1ubuntu1_amd64.deb 139cb82e16e75fcdd4a56562804ff9bfb482b65d0929580d621d28088075a27e"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/llvm-18-runtime_18.1.3-1ubuntu1_amd64.deb 1ad04ff658929491f8bf30fcf6454e07b1815a2b04164f1894156e92c91ef895"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  entry="pool/universe/l/llvm-toolchain-18/llvm-18-tools_18.1.3-1ubuntu1_amd64.deb e7fd06b3b8ba4b9327bebfc1b0f2293ceaf6896da9d054bf3fdc510f21445df5"
  n=$((n+1)); file=$(basename "${entry%% *}"); sha="${entry##* }"
  say "toolchain package $n/$total: $file"
  if [ ! -f "$debdir/$file" ] || ! echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 30 -o "$debdir/$file.part" "$base/${entry%% *}" || die "pinned toolchain download failed: $file"
    mv "$debdir/$file.part" "$debdir/$file"
  fi
  echo "$sha  $debdir/$file" | sha256sum -c - >/dev/null || die "pinned toolchain package checksum mismatch: $file"
  n=0
  for entry in "$debdir"/*.deb; do
    n=$((n+1)); echo "extracting toolchain package $n/$total: $(basename "$entry")"
    dpkg-deb -x "$entry" "$TC" || die "extract failed: $entry"
  done
  say "pinned toolchain extracted to $TC"
}
if ! tc_exact; then
  if [ -n "$TOOLCHAIN_DIR" ]; then
    die "TOOLCHAIN_DIR=$TOOLCHAIN_DIR does not hold the exact pinned toolchain (clang 18.1.3 + LLD 18.1.3 + aarch64 gcc 13.3.0) - refusing to use any other compiler"
  fi
  fetch_pinned_toolchain
  tc_exact || die "downloaded toolchain is not the exact pinned set (clang 18.1.3 + LLD 18.1.3 + aarch64 gcc 13.3.0) - refusing to build with any other compiler"
fi
export LD_LIBRARY_PATH="$TC/usr/lib/x86_64-linux-gnu:$TC/usr/lib/llvm-18/lib"
export PATH="$TC/usr/lib/llvm-18/bin:$TC/usr/bin:$PATH"
CLANG="$TC/usr/lib/llvm-18/bin/clang"
LLD="$TC/usr/lib/llvm-18/bin/ld.lld"
LLVM_AR="$TC/usr/lib/llvm-18/bin/llvm-ar"
LLVM_NM="$TC/usr/lib/llvm-18/bin/llvm-nm"
LLVM_OBJCOPY="$TC/usr/lib/llvm-18/bin/llvm-objcopy"
LLVM_OBJDUMP="$TC/usr/lib/llvm-18/bin/llvm-objdump"
LLVM_STRIP="$TC/usr/lib/llvm-18/bin/llvm-strip"
CROSS="$TC/usr/bin/aarch64-linux-gnu-"
CROSS32="$TC/usr/bin/arm-linux-gnueabi-"
export KBUILD_BUILD_USER=BilluHunter
# -fno-builtin-wcslen: safety net so no compiler ever turns a wide-char
# loop into a wcslen() call - the kernel provides no such function and
# the vmlinux link dies on it (seen with a newer system clang in CIFS).
# ccache: used automatically if installed (big speedup on rebuilds);
# the build works exactly the same without it.
CC_USE="$CLANG"
if command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="$WORK/ccache"
  mkdir -p "$CCACHE_DIR"
  CC_USE="ccache $CLANG"
  say "ccache found - compiler cache enabled at $CCACHE_DIR"
else
  note "ccache not installed - building without compiler cache (optional: install ccache for faster rebuilds)"
fi
# Array, not a string: CC_USE can be "ccache /path/clang" (two words).
# In a plain string expanded unquoted, make would get CC=ccache plus the
# clang path as a separate target, and ccache would choke on the flags
# (seen on Kali, where ccache is installed; the VM test had none).
MAKEARGS=(ARCH=arm64 "CC=$CC_USE" "LD=$LLD" "AR=$LLVM_AR" "NM=$LLVM_NM" "OBJCOPY=$LLVM_OBJCOPY" "OBJDUMP=$LLVM_OBJDUMP" "STRIP=$LLVM_STRIP" "CROSS_COMPILE=$CROSS" "CROSS_COMPILE_ARM32=$CROSS32" CLANG_TRIPLE=aarch64-linux-gnu- "KCFLAGS=-fno-builtin-wcslen -Wno-error=implicit-function-declaration -Wno-error=strict-prototypes -Wno-error=implicit-int -DOPLUS_MM_DIRVER_FB_EVENT_TO_DISPLAY=0 -DOPLUS_DISPLAY_EVENTID_GPU_FAULT=0 -DMM_FB_KEY_RATELIMIT_30MIN=0 -DOEM_RELEASE=0 -DSA_SLIDE=0 -DOHM_SCHED_FSYNC=0 -DOHM_SCHED_SCHEDLATENCY=1 -DOHM_SCHED_IOWAIT=2 -DOHM_SCHED_DSTATE=3 -DHEAVY_LOAD_RUNTIME=0 -DIRQ_NAME_ABORT=0 -DWS_CNT_ABORT=1 -DWS_CNT_POWERKEY=2 -DWS_CNT_RTCALARM=4 -DIRQ_NAME_WAKE_SUM=0 -DWS_CNT_SUM=8 -DIRQ_NAME_GLINK=0 -DWS_CNT_MODEM=16 -DWS_CNT_WLAN=32 -DWS_CNT_ADSP=64 -DWS_CNT_CDSP=128 -DWS_CNT_SLPI=256 -DOPLUS_DISPLAY_POWER_DOZE=2 -DOPLUS_DISPLAY_POWER_DOZE_SUSPEND=3 -DOPLUS_DISPLAY_POWER_OFF=0 -DOPLUS_DISPLAY_POWER_ON=1")

kmake() { make -C "$KSRC" O="$KOUT" "${MAKEARGS[@]}" -j"$JOBS" "$@"; }

# Apply a patch file once (idempotent): skip if already applied.
# Optional $2/$3: a marker file + string proving the patch payload is in
# the tree. Needed when a later patch in the proven order edits the same
# context lines (16-bbr2 vs 16-bbr2fix on inet_connection_sock.h;
# btclone vs the FIX3 BT files on hci.h/hci_core.c/btusb.c): both the
# forward and reverse dry-runs then fail even though the patch is fully
# applied, so the marker grep is the correct applied-proof.
apply_patch() {
  local p="$1" mfile="${2:-}" mstr="${3:-}"
  if patch -d "$KSRC" -p1 --dry-run -R < "$p" >/dev/null 2>&1; then
    echo "  already applied: $(basename "$p")"
  elif patch -d "$KSRC" -p1 --dry-run < "$p" >/dev/null 2>&1; then
    patch -d "$KSRC" -p1 < "$p" >/dev/null && echo "  applied: $(basename "$p")"
  elif [ -n "$mfile" ] && grep -q "$mstr" "$KSRC/$mfile" 2>/dev/null; then
    echo "  already applied (marker verified; later patch overlaps context): $(basename "$p")"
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

stage "0 - Toolchain check (pinned exact, no system compiler)"
echo "toolchain: $TC"
"$CLANG" --version | head -1
"$LLD" --version | head -1
${CROSS}gcc --version | head -1
${CROSS32}gcc --version | head -1
tc_exact || die "toolchain is not the exact pinned set (clang 18.1.3 + LLD 18.1.3 + aarch64 gcc 13.3.0) - stopping, system compiler will not be used"
echo "pinned toolchain verified: clang 18.1.3 + LLD 18.1.3 + gcc 13.3.0"
command -v git zip unzip openssl python3 cpio >/dev/null || die "missing host tools (git/zip/unzip/openssl/python3/cpio)"

# ------------------------------------------------------------------- source
stage "1 - Kernel source (OxygenOS $KERNEL_BRANCH)"
if [ -d "$KSRC/.git" ] && ! git -C "$KSRC" rev-parse -q --verify HEAD >/dev/null 2>&1; then
  note "incomplete kernel source clone found (interrupted run) - removing and re-cloning"
  rm -rf "$KSRC"
fi
if [ ! -d "$KSRC/.git" ]; then
  run_live "kernel source clone" git clone --progress --depth=1 --single-branch -b "$KERNEL_BRANCH" "$KERNEL_REPO" "$KSRC"
  # Pin to the proven BUILD-11 commit (branch HEAD moves and the
  # unpinned 2026-12-12 build crashed on test-boot). The branch ref
  # stays available for the Stage 2 port diff.
  run_live "kernel source pinned commit fetch" git -C "$KSRC" fetch --progress --depth=1 origin "$KERNEL_COMMIT"
  git -C "$KSRC" checkout -q "$KERNEL_COMMIT" \
    || die "pinned kernel commit $KERNEL_COMMIT checkout failed"
else
  echo "source already cloned - reusing"
  if ! grep -q 'SUSFS_VERSION "v2.4.0"' "$KSRC/include/linux/susfs.h" 2>/dev/null \
     && [ "$(git -C "$KSRC" rev-parse HEAD)" != "$KERNEL_COMMIT" ]; then
    run_live "kernel source pinned commit fetch" git -C "$KSRC" fetch --progress --depth=1 origin "$KERNEL_COMMIT"
    git -C "$KSRC" checkout -q "$KERNEL_COMMIT" \
      || die "pinned kernel commit $KERNEL_COMMIT checkout failed (dirty tree?)"
  fi
fi
# OxygenOS OSS tree: vendor/oplus code is absent, leaving broken
# symlinks (e.g. block/oplus_foreground_io_opt -> vendor tree).
# Kconfig sources block/oplus_foreground_io_opt/Kconfig, so config
# fails outright. Replace that broken symlink with a stub dir whose
# Kconfig defines the symbol (default n) and an empty Makefile;
# the OPLUS FG IO opt feature itself is absent - gap noted.
if [ -L "$KSRC/block/oplus_foreground_io_opt" ] \
   && [ ! -e "$KSRC/block/oplus_foreground_io_opt/Kconfig" ]; then
  rm "$KSRC/block/oplus_foreground_io_opt"
  mkdir -p "$KSRC/block/oplus_foreground_io_opt"
  printf 'config OPLUS_FG_IO_OPT\n\tbool "OPLUS foreground IO opt (vendor code absent in OSS tree)"\n\tdefault n\n' \
    > "$KSRC/block/oplus_foreground_io_opt/Kconfig"
  : > "$KSRC/block/oplus_foreground_io_opt/Makefile"
  echo "stubbed broken vendor symlink: block/oplus_foreground_io_opt (feature absent, gap noted)"
fi
# Generic: every Kconfig "source <path>" whose file is absent in the
# OSS tree (vendor/oplus code not published) gets an empty stub so
# defconfig can parse. Symbols from those files stay unset - gaps.
python3 - "$KSRC" <<'PYEOF'
import os, re, sys
root = sys.argv[1]
made = []
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        continue
    for name in fn:
        if not name.startswith('Kconfig'):
            continue
        p = os.path.join(dp, name)
        try:
            text = open(p, errors='replace').read()
        except OSError:
            continue
        for m in re.finditer(r'^\s*source\s+"?([^\s"]+)"?', text, re.M):
            rel = m.group(1)
            if '$' in rel:
                continue
            target = os.path.join(root, rel)
            if not os.path.exists(target):
                # parent may itself be a broken vendor symlink
                parent = os.path.dirname(target)
                parts = os.path.relpath(parent, root).split(os.sep)
                cur = root
                for part in parts:
                    cur = os.path.join(cur, part)
                    if os.path.islink(cur) and not os.path.exists(cur):
                        os.unlink(cur)
                        os.makedirs(cur)
                os.makedirs(parent, exist_ok=True)
                if os.path.islink(target):
                    os.unlink(target)
                open(target, 'w').write('# stub: vendor code absent in OSS tree\n')
                made.append(rel)
for rel in sorted(set(made)):
    print('stubbed missing Kconfig source:', rel)
PYEOF
# Generic: replace every broken vendor symlink with a stub (empty
# dir + Makefile/Kconfig, or empty file) so kbuild does not die on
# missing vendor/oplus code. Features behind them stay absent.
python3 - "$KSRC" <<'PYEOF'
import os, sys
root = sys.argv[1]
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        dn[:] = []
        continue
    for name in list(dn) + list(fn):
        p = os.path.join(dp, name)
        if os.path.islink(p) and not os.path.exists(p):
            rel = os.path.relpath(p, root)
            os.unlink(p)
            if '.' in name and not name.endswith(('.dtsi',)):
                open(p, 'w').write('/* stub: vendor code absent in OSS tree */\n')
            else:
                os.makedirs(p, exist_ok=True)
                open(os.path.join(p, 'Makefile'), 'w').write('# stub\n')
                open(os.path.join(p, 'Kconfig'), 'w').write('# stub\n')
            print('stubbed broken vendor symlink:', rel)
PYEOF
# Generic: Makefile obj-... += dir/ entries whose directory is absent
# (vendor code) get an empty stub dir + Makefile.
python3 - "$KSRC" <<'PYEOF'
import os, re, sys
root = sys.argv[1]
# Missing vendor headers referenced by #include <...>
# Existence must be checked across every real include base (uapi and
# generated included): an empty stub in include/linux/<x> shadows the
# real include/uapi/linux/<x> and breaks the build (posix_types,
# android/binder, can, ...). asm/* is never stubbed: it resolves via
# arch/arm64/include/generated asm-generic wrappers.
inc_re = re.compile(r'#\s*include\s*<((?:linux|soc)/[^>]+)>')
inc_bases = ('include', 'include/uapi', 'arch/arm64/include',
             'arch/arm64/include/uapi', 'arch/arm64/include/generated',
             'arch/arm64/include/generated/uapi', 'include/generated')
generated_hdrs = {'linux/autoconf.h', 'linux/utsrelease.h',
                  'linux/compile.h', 'linux/bounds.h',
                  'linux/timeconst.h', 'linux/kheaders.h',
                  'linux/config.h', 'linux/version.h',
                  'generated/autoconf.h', 'generated/utsrelease.h',
                  'generated/compile.h', 'generated/asm-offsets.h'}
for dp, dn, fn in os.walk(root):
    rel_dp = os.path.relpath(dp, root)
    parts = [] if rel_dp == '.' else rel_dp.split(os.sep)
    if '.git' in parts or (parts and parts[0] in ('tools', 'Documentation')):
        dn[:] = []
        continue
    if parts[:1] == ['arch'] and len(parts) == 1:
        dn[:] = [d for d in dn if d in ('arm64', 'arm')]
        continue
    for name in fn:
        if not name.endswith(('.c', '.h')):
            continue
        try:
            text = open(os.path.join(dp, name), errors='replace').read()
        except OSError:
            continue
        for rel in inc_re.findall(text):
            if rel in generated_hdrs:
                continue
            for base in inc_bases:
                target = os.path.join(root, base, rel)
                if os.path.exists(target):
                    break
            else:
                target = os.path.join(root, 'include', rel)
                parent = os.path.dirname(target)
                parts = os.path.relpath(parent, root).split(os.sep)
                cur = root
                for part in parts:
                    cur = os.path.join(cur, part)
                    if os.path.islink(cur) and not os.path.exists(cur):
                        os.unlink(cur)
                        os.makedirs(cur)
                os.makedirs(parent, exist_ok=True)
                if os.path.islink(target):
                    os.unlink(target)
                if rel.endswith('task_cpustats.h'):
                    open(target, 'w').write(
                        '/* stub: task_cpustats vendor header absent */\n'
                        '#define MAX_CTP_WINDOW 32\n'
                        'struct task_cpustat { unsigned long begin, end; int pid, tgid, freq; char comm[16]; };\n'
                        'struct kernel_task_cpustat { struct task_cpustat cpustat[MAX_CTP_WINDOW]; };\n')
                elif rel.endswith('sched_assist_fork.h'):
                    open(target, 'w').write(
                        '/* stub: sched_assist vendor code absent */\n'
                        'struct task_struct;\n'
                        'static inline void init_task_ux_info(struct task_struct *p) {}\n')
                else:
                    open(target, 'w').write('/* stub: vendor header absent in OSS tree */\n')
                print('stubbed missing vendor header:', rel)
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        dn[:] = []
        continue
    if 'Makefile' not in fn:
        continue
    try:
        text = open(os.path.join(dp, 'Makefile'), errors='replace').read()
    except OSError:
        continue
    for m in re.finditer(r'^\s*obj-[^\s]+\s*\+=\s*([A-Za-z0-9_.\-/]+)/\s*$', text, re.M):
        target = os.path.join(dp, m.group(1))
        if not os.path.exists(target):
            if os.path.islink(target):
                os.unlink(target)
            os.makedirs(target, exist_ok=True)
            open(os.path.join(target, 'Makefile'), 'w').write('# stub\n')
            print('stubbed missing Makefile dir:', os.path.relpath(target, root))
PYEOF
# Missing vendor relative includes + defconfig symbols whose Kconfig
# definition lived in absent vendor code (e.g. CONFIG_OPLUS_HEALTHINFO
# gates struct request_queue.in_flight; without the symbol the field
# vanishes and blkdev.h breaks). Stub both, loudly.
python3 - "$KSRC" <<'PYEOF'
import os, re, sys
root = sys.argv[1]
rel_re = re.compile(r'#\s*include\s*"((?:\.\./[^"]+|oplus[^"]*\.h))"')
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        dn[:] = []
        continue
    for name in fn:
        if not name.endswith(('.c', '.h', '.S')):
            continue
        try:
            text = open(os.path.join(dp, name), errors='replace').read()
        except OSError:
            continue
        for rel in rel_re.findall(text):
            if 'generated/' in rel:
                continue
            # ../fs/mount.h style: resolves via include path to the
            # real file under root; do not stub a shadow copy.
            if rel.startswith('../') and os.path.exists(os.path.join(root, rel[3:])):
                continue
            if os.path.exists(os.path.join(root, 'include', rel)):
                continue
            target = os.path.normpath(os.path.join(dp, rel))
            if not os.path.exists(target):
                parent = os.path.dirname(target)
                parts = os.path.relpath(parent, root).split(os.sep)
                cur = root
                for part in parts:
                    cur = os.path.join(cur, part)
                    if os.path.islink(cur) and not os.path.exists(cur):
                        os.unlink(cur)
                        os.makedirs(cur)
                os.makedirs(parent, exist_ok=True)
                if os.path.islink(target):
                    os.unlink(target)
                if target.endswith('oplus_phoenix.h'):
                    open(target, 'w').write(
                        '/* stub: phoenix vendor code absent in OSS tree */\n'
                        'enum { KERNEL_MM_INIT_DONE, KERNEL_LOCAL_IRQ_ENABLE,\n'
                        'KERNEL_DELAYACCT_INIT_DONE, KERNEL_DRIVER_INIT_DONE,\n'
                        'KERNEL_DO_INITCALLS_DONE, KERNEL_INIT_DONE,\n'
                        'KERNEL_DO_BASIC_SETUP_DONE };\n'
                        'static inline void phx_set_boot_stage(int stage) {}\n')
                else:
                    open(target, 'w').write('/* stub: vendor header absent in OSS tree */\n')
                print('stubbed missing relative vendor header:',
                      os.path.relpath(target, root))
# defconfig symbols with no Kconfig definition anywhere
defined = set()
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        dn[:] = []
        continue
    for name in fn:
        if name.startswith('Kconfig'):
            try:
                text = open(os.path.join(dp, name), errors='replace').read()
            except OSError:
                continue
            defined.update(re.findall(r'^\s*(?:menu)?config\s+([A-Za-z0-9_]+)',
                                      text, re.M))
defconfig = os.path.join(root, 'arch/arm64/configs/vendor/sm8150-perf_defconfig')
wanted = {}
for line in open(defconfig, errors='replace'):
    m = re.match(r'CONFIG_([A-Za-z0-9_]+)=([ym])\s*$', line.strip())
    if m:
        wanted[m.group(1)] = m.group(2)
missing = {k: v for k, v in wanted.items() if k not in defined}
if missing:
    with open(os.path.join(root, 'arch/arm64/Kconfig'), 'a') as f:
        f.write('\n# Stub symbols: vendor Kconfig absent in OSS tree\n')
        for sym in sorted(missing):
            f.write('config %s\n\ttristate "%s (vendor stub)"\n\tdefault %s\n'
                    % (sym, sym, missing[sym]))
    print('stubbed missing defconfig Kconfig symbols:',
          ', '.join(sorted(missing)))
PYEOF
# Known vendor stub headers needing real declarations (broken-symlink
# scan may have created them empty first): write contents explicitly.
mkdir -p "$KSRC/include/linux"
cat > "$KSRC/include/linux/task_cpustats.h" <<'EOF'
/* stub: task_cpustats vendor header absent in OSS tree */
#define MAX_CTP_WINDOW 32
struct task_cpustat { unsigned long begin, end; int pid, tgid, freq; char comm[16]; };
struct kernel_task_cpustat { struct task_cpustat cpustat[MAX_CTP_WINDOW]; };
EOF
echo "wrote task_cpustats stub header with struct definitions"
# kgsl uses kevent enum id without including its header in OOS tree
sed -i 's/OPLUS_MM_DIRVER_FB_EVENT_ID_GPU_FAULT/409/g' \
  "$KSRC/drivers/gpu/msm/kgsl_drawobj.c" 2>/dev/null || true
# oplus display private api stub: pull real dsi_display definition
for d in drivers/gpu/drm/msm/sde drivers/gpu/drm/msm/dsi-staging; do
  mkdir -p "$KSRC/$d"
  cat > "$KSRC/$d/oplus_display_private_api.h" <<'EOF'
/* stub: oplus display private api absent in OSS tree */
#include "../dsi-staging/dsi_display.h"
#define CUST_A_TRANS 0
#define CUST_A_OPAQUE 1
#define CUST_A_NO 2
#define OPLUS_DISPLAY_POWER_ON 1
EOF
done
# touchscreen vendor headers absent: stub with types touch.c needs
mkdir -p "$KSRC/drivers/input/touchscreen/oplus_touchscreen"
cat > "$KSRC/drivers/input/touchscreen/oplus_touchscreen/tp_devices.h" <<'EOF'
/* stub: tp_devices vendor header absent in OSS tree */
enum { TP_UNKNOWN, TP_OFILM, TP_BIEL, TP_TRULY, TP_BOE, TP_G2Y, TP_TPK,
       TP_JDI, TP_TIANMA, TP_SAMSUNG, TP_DSJM, TP_BOE_B8 };
struct tp_dev_name { int type; char *name; };
EOF
cat > "$KSRC/drivers/input/touchscreen/oplus_touchscreen/touchpanel_common.h" <<'EOF'
/* stub: touchpanel_common vendor header absent in OSS tree */
struct hw_resource { int TX_NUM, RX_NUM; };
struct manufacture_info { char manufacture[32]; char version[32]; char *fw_path; };
struct firmware_headfile { const unsigned char *firmware_data; int firmware_size; };
struct panel_info {
	int project_num;
	int *platform_support_project;
	int *platform_support_project_dir;
	char **platform_support_commandline;
	char *test_limit_name;
	int tp_type;
	struct manufacture_info manufacture_info;
	char *fw_name;
	char *chip_name;
	struct firmware_headfile firmware_headfile;
};
struct touchpanel_data { struct panel_info panel_data; struct hw_resource hw_res; };
#define MAX_FW_NAME_LENGTH 64
static const unsigned char FW_18621_HX83112A_NF_DSJM[] = {0};
static const unsigned char FW_17951_NT36525C_BOE[] = {0};
static const unsigned char FW_17951_NT36525C_JDI[] = {0};
EOF
cat > "$KSRC/drivers/gpu/drm/msm/dsi-staging/oplus_dc_diming.h" <<'EOF'
/* stub: oplus dc diming vendor header absent in OSS tree */
struct dsi_panel;
struct dsi_panel_cmd_set;
extern int oplus_seed_backlight;
static inline struct dsi_panel_cmd_set *
oplus_dsi_update_seed_backlight(struct dsi_panel *panel, int bl, int type)
{ return 0; }
#define OPLUS_DISPLAY_AOD_SCENE 1
#define OPLUS_DISPLAY_AOD_HBM_SCENE 2
#define OPLUS_DISPLAY_POWER_DOZE 2
#define OPLUS_DISPLAY_POWER_DOZE_SUSPEND 3
#define OPLUS_DISPLAY_POWER_OFF 0
EOF
cat > "$KSRC/drivers/gpu/drm/msm/oplus_mm_kevent_fb.h" <<'EOF'
/* stub wrapper: real kevent header in oplus/ */
#include "oplus/oplus_mm_kevent_fb.h"
EOF
# dsi-staging kevent stub must pull real enum header from oplus/
cat > "$KSRC/drivers/gpu/drm/msm/dsi-staging/oplus_mm_kevent_fb.h" <<'EOF'
/* stub wrapper: real kevent header in ../oplus/ */
#include "../oplus/oplus_mm_kevent_fb.h"
#define OPLUS_DISPLAY_NORMAL_SCENE 0
EOF
# sde_kms uses oplus power wrapper name; map to real function
sed -i 's/dsi_display_oplus_set_power/dsi_display_set_power/g' \
  "$KSRC/drivers/gpu/drm/msm/sde/sde_kms.c" 2>/dev/null || true
# Rootguard anti-root vendor code absent: drop its obj lines outright
# (config disable alone did not stop oplus_root.o building).
sed -i '/rootguard\//d; /oplus_root\.o/d' "$KSRC/arch/arm64/kernel/Makefile"
echo "dropped rootguard/oplus_root obj lines (vendor absent, gap noted)"
echo "kernel source commit: $(git -C "$KSRC" rev-parse HEAD) (pinned: $KERNEL_COMMIT)"
git -C "$KSRC" log --oneline -1

# ------------------------------------------------- KernelSU-Next + SuSFS port
# Proven method (Build 2 record): the KSU 3.4.2 + SuSFS v2.4.0 integration
# was ported from crDroid's own 17.0 branch of the same repo - NOT from
# vanilla upstream KernelSU-Next (which has no in-tree SuSFS for 4.14).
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
# Donor KSU patch reverts vfs_open call to 2-arg form; OOS internal.h
# declares 3-arg vfs_open(path, file, cred). Restore cred argument.
sed -i 's/error = vfs_open(&path, file);/error = vfs_open(\&path, file, current_cred());/' "$KSRC/fs/namei.c"
grep -n "vfs_open" "$KSRC/fs/namei.c" || true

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
  elif [ "$p" = "12-sound-control-wcd934x.patch" ] \
       && [ ! -f "$KSRC/techpack/audio/asoc/codecs/wcd934x/wcd934x.c" ]; then
    # OxygenOS H.40 tree has no techpack/audio source (stub only);
    # wcd934x ships as stock vendor module audio_wcd934x.ko. Sound
    # Control cannot be built into this tree - loud skip, gap noted.
    echo "  SKIPPED (no techpack/audio source in OOS tree, stock audio_wcd934x.ko stays): $p"
  elif [ "$p" = "14-sound-control-enable-fix.patch" ]; then
    apply_sound_control_enable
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
if [ -f "$FEAT" ] && grep -q "SCHED_FEAT(NEXT_BUDDY, false)" "$FEAT"; then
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

# ------------------------------------------------------------------- config
stage "5 - Config (defconfig + NetHunter fragment)"
mkdir -p "$WORK/keys"
if [ ! -f "$WORK/keys/signing_key.pem" ]; then
  openssl req -new -nodes -utf8 -sha256 -days 36500 -batch -x509 \
    -subj "/CN=BilluHunter NetHunter kernel/" \
    -newkey rsa:2048 -keyout "$WORK/keys/signing_key.pem" \
    -out "$WORK/keys/signing_key.pem" 2>/dev/null
  openssl x509 -in "$WORK/keys/signing_key.pem" -out "$WORK/keys/signing_key.x509" 2>/dev/null
  echo "module signing key generated (fresh key - see GAPS.md)"
fi
kmake vendor/sm8150-perf_defconfig
# OxygenOS tree has no vendor/oplus.config (crDroid-only file); merge only if present.
if [ -f "$KSRC/arch/arm64/configs/vendor/oplus.config" ]; then
  "$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KOUT" "$KOUT/.config" \
    "$KSRC/arch/arm64/configs/vendor/oplus.config" >/dev/null
else
  echo "vendor/oplus.config absent in OxygenOS tree - skipping (expected)"
fi
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KOUT" "$KOUT/.config" \
  "$SCRIPT_DIR/nethunter-full.config" >/dev/null
"$KSRC/scripts/config" --file "$KOUT/.config" \
  --set-str MODULE_SIG_KEY "$WORK/keys/signing_key.pem" || true
# BUILD-11 config parity (crash fix, 2026-12-22): the defconfig enables
# ThinLTO + Shadow Call Stack. Stock crDroid boots with those ON, but
# stock is built with clang 21; this script pins clang 18.1.3, and the
# clang18+ThinLTO+SCS build crashed into 900E on test-boot. BUILD-11
# (proven) has LTO_NONE and SCS off - force the same here.
"$KSRC/scripts/config" --file "$KOUT/.config" \
  --enable LTO_NONE --disable THINLTO --disable LTO_CLANG \
  --disable SHADOW_CALL_STACK --enable ROP_PROTECTION_NONE || true
# Stock F.22 config: MODULE_SIG=y, MODULE_SIG_FORCE=y, SIG_SHA512.
# Match the stock hash so sign-file output matches kernel expectation.
"$KSRC/scripts/config" --file "$KOUT/.config" \
  --enable MODULE_SIG --enable MODULE_SIG_SHA512 \
  --disable MODULE_SIG_SHA1 --disable MODULE_SIG_SHA224 \
  --disable MODULE_SIG_SHA256 --disable MODULE_SIG_SHA384 \
  --disable MODULE_SIG_SHA3_256 --disable MODULE_SIG_SHA3_384 \
  --disable MODULE_SIG_SHA3_512 || true
"$KSRC/scripts/config" --file "$KOUT/.config" --disable LOCALVERSION_AUTO || true
# BBR2 not ported to OOS TCP yet (see stage 3 skip): fall back to
# in-tree BBR v1 as default congestion control instead of cubic.
if ! grep -q "config TCP_CONG_BBR2" "$KSRC/net/ipv4/Kconfig"; then
  "$KSRC/scripts/config" --file "$KOUT/.config" \
    --enable TCP_CONG_BBR --enable DEFAULT_BBR \
    --disable DEFAULT_BBR2 || true
  echo "BBR2 absent in OOS tree - BBR v1 set as default (gap noted)"
fi
# Sir order 2026-12-23: name visible in version line (Settings About)
# Vendor features whose code/headers are absent in OSS tree and whose
# stub symbol would break core headers (jank struct in task_struct,
# nandswap.h include in swap.h): disable, gap noted.
"$KSRC/scripts/config" --file "$KOUT/.config" \
  --disable OPLUS_JANK_INFO --disable NANDSWAP \
  --disable OPLUS_FEATURE_QCOM_MINIDUMP_ENHANCE \
  --disable OPLUS_SECURE_GUARD --disable OPLUS_SECURE \
  --disable OPLUS_SECURE_COMMON --disable OPLUS_SECURE_QCOM \
  --disable PHYSICAL_ANTI_FRAGMENTATION --disable VMALLOC_DEBUG \
  --disable KMALLOC_DEBUG --disable VIRTUAL_RESERVE_MEMORY || true
echo "disabled vendor-absent features: OPLUS_JANK_INFO NANDSWAP OPLUS_FEATURE_QCOM_MINIDUMP_ENHANCE OPLUS_SECURE_GUARD OPLUS_SECURE* (gap noted)"
"$KSRC/scripts/config" --file "$KOUT/.config" --set-str LOCALVERSION "-perf-BilluHunter" || true
kmake olddefconfig
# Assert the parity settings survived olddefconfig; a silent revert
# would rebuild the crashing combination, so stop the build instead.
grep -q '^CONFIG_LTO_NONE=y' "$KOUT/.config" \
  || die "CONFIG_LTO_NONE not set in final .config - refusing to build"
if grep -qE '^CONFIG_(THINLTO|LTO_CLANG|SHADOW_CALL_STACK)=y' "$KOUT/.config"; then
  die "ThinLTO/SCS still enabled in final .config - refusing to build"
fi
if grep -q "^CONFIG_LOCALVERSION_AUTO=y" "$KOUT/.config"; then die "LOCALVERSION_AUTO still on - kernel version would carry -dirty"; fi
grep -q '^CONFIG_LOCALVERSION="-perf-BilluHunter"' "$KOUT/.config" || die "LOCALVERSION name missing - Sir name would not show in version line"
echo "config parity verified: LTO_NONE=y, ThinLTO off, Shadow Call Stack off"
grep -E "^CONFIG_KSU=|^CONFIG_KSU_SUSFS=|^CONFIG_TCP_CONG_BBR2=|^CONFIG_R8188EU=" "$KOUT/.config" || true
# Fail-hard feature asserts (2026-12-24): silent config loss must stop build.
for cfg in CONFIG_KSU CONFIG_KSU_SUSFS CONFIG_HID CONFIG_BT_RFCOMM CONFIG_CAN CONFIG_USB_GADGET CONFIG_MAC80211 CONFIG_CFG80211 CONFIG_OVERLAY_FS CONFIG_MODULE_SIG; do
  grep -qE "^${cfg}=(y|m)$" "$KOUT/.config" || die "$cfg missing in final .config - refusing to build"
done
grep -q '^CONFIG_MODULE_SIG_SHA512=y' "$KOUT/.config" \
  || die "CONFIG_MODULE_SIG_SHA512 missing in final .config - stock F.22 expects sha512 signing"
echo "feature config verified: KSU, SUSFS, HID, BT_RFCOMM, CAN, USB_GADGET, MAC80211, CFG80211, OVERLAY_FS, MODULE_SIG_SHA512"
# Fragment-vs-final diff gate: every fragment symbol olddefconfig dropped
# is listed in the log (never silent). Critical symbols already die above;
# the rest must be reviewed in the build report, not assumed present.
FRAG_DROPPED="$WORK/fragment-dropped.txt"; : > "$FRAG_DROPPED"
while IFS='=' read -r sym val; do
  case "$sym" in CONFIG_*) ;; *) continue;; esac
  case "$val" in y|m) ;; *) continue;; esac
  grep -qE "^${sym}=(y|m)$" "$KOUT/.config" || echo "$sym=$val" >> "$FRAG_DROPPED"
done < "$SCRIPT_DIR/nethunter-full.config"
echo "fragment symbols dropped by olddefconfig: $(wc -l < "$FRAG_DROPPED") (listed below, review required)"
cat "$FRAG_DROPPED"
# R1 warning (2026-12-24, unverified): stock release 4.14.180-perf+ with
# MODVERSIONS+SIG_FORCE; our LOCALVERSION changes vermagic, so the 32
# stock vendor modules may refuse to load. Test-boot lsmod proof required.
echo "WARNING R1: vermagic differs from stock 4.14.180-perf+ - stock vendor module load UNVERIFIED, test-boot proof required"
echo "config ready: $(grep -c '^CONFIG_' "$KOUT/.config") symbols"

# -------------------------------------------------------------- kernel build
stage "6 - Kernel + in-tree modules build"
# Re-stub vendor dirs referenced by Makefiles (some stubs created in
# stage 1 do not survive later stages): empty Makefile if missing.
for d in mm/oplus_healthinfo fs/proc/oplus_healthinfo mm/multi_kswapd mm/task_mem; do
  if [ ! -f "$KSRC/$d/Makefile" ]; then
    [ -L "$KSRC/$d" ] && rm "$KSRC/$d"
    mkdir -p "$KSRC/$d"
    printf '# stub: vendor code absent in OSS tree\n' > "$KSRC/$d/Makefile"
    echo "stubbed missing Makefile dir (stage6): $d"
  fi
done
python3 - "$KSRC" <<'PYEOF'
import os, re, sys
root = sys.argv[1]
for dp, dn, fn in os.walk(root):
    if '.git' in dp.split(os.sep):
        dn[:] = []
        continue
    if 'Makefile' not in fn:
        continue
    try:
        text = open(os.path.join(dp, 'Makefile'), errors='replace').read()
    except OSError:
        continue
    for m in re.finditer(r'obj-[^\s]+\s*\+=\s*([A-Za-z0-9_.\-/]+)/', text):
        target = os.path.join(dp, m.group(1))
        if not os.path.isfile(os.path.join(target, 'Makefile')):
            if os.path.islink(target):
                os.unlink(target)
            os.makedirs(target, exist_ok=True)
            open(os.path.join(target, 'Makefile'), 'w').write('# stub\n')
            print('stubbed missing Makefile dir (stage6 scan):',
                  os.path.relpath(target, root))
PYEOF
# Checkpoint: skip the ~35-40 min recompile when nothing that feeds it
# changed. Stage 5 regenerates .config every run (new mtime), so kbuild
# rebuilds almost everything even for an identical config. The stamp
# pins the config content hash + the patched-source state (git status
# of the kernel tree). Any real change -> full build. (Added
# 2026-12-10 after attempt 36; user order: no more full Stage 6
# reruns after a late-stage error or a VM reboot.)
CKPT="$WORK/stage6-checkpoint.stamp"
CFG_HASH="$(sha256sum "$KOUT/.config" | awk '{print $1}')"
SRC_HASH="$(git -C "$KSRC" status --porcelain 2>/dev/null | sha256sum | awk '{print $1}')"
if [ -f "$CKPT" ] && [ -f "$KOUT/arch/arm64/boot/Image" ] && [ -f "$KOUT/Module.symvers" ] \
   && [ "$(sed -n 1p "$CKPT")" = "$CFG_HASH" ] && [ "$(sed -n 2p "$CKPT")" = "$SRC_HASH" ]; then
  echo "Stage 6 checkpoint hit - config and source unchanged, compile skipped"
else
  run_live "kernel + in-tree modules compile" kmake
  printf '%s\n%s\n' "$CFG_HASH" "$SRC_HASH" > "$CKPT"
  echo "Stage 6 checkpoint saved"
fi
if [ -f "$KOUT/include/generated/utsrelease.h" ]; then grep UTS_RELEASE "$KOUT/include/generated/utsrelease.h"; grep -q dirty "$KOUT/include/generated/utsrelease.h" && die "kernel release still carries -dirty"; fi
cp "$KOUT/arch/arm64/boot/Image" "$RAW/Image"
[ -f "$KOUT/arch/arm64/boot/dtbo.img" ] && cp "$KOUT/arch/arm64/boot/dtbo.img" "$RAW/dtbo.img" || true
find "$KOUT/arch/arm64/boot/dts" -name "*.dtb" -exec cp {} "$RAW/" \; 2>/dev/null || true
find "$KOUT" -name "*.ko" -exec cp {} "$RAW/" \;
echo "raw modules collected: $(find "$RAW" -name '*.ko' | wc -l)"

# ------------------------------------------------------- patched QCACLD WLAN
# Proven method: V0lk3n's QCACLD-3.0 overlay (frame injection subsystem +
# global monitor mode hardening) on top of our tree, built as M= module
# against the main build output. Ships inside the MODULE zip (Option B,
# 2026-12-24): F.22 vendor is EROFS read-only with no vendor_dlkm, so the
# patched driver is bind-mounted over /vendor/lib/modules/qca_cld3_wlan.ko
# at post-fs-data, before vendor init insmods it. Kernel zip = kernel only.
# NOTE: bundled QCACLD is 5.1-generation, stock F.22 is 5.2.022.4J -
# firmware/board-data pairing on F.22 is UNVERIFIED.
if [ "$SKIP_QCACLD" = "0" ]; then
  stage "7 - Patched QCACLD-3.0 WLAN"
  # Driver + dependency ship inside this package (vendor-drivers.tar.xz,
  # V0lk3n credit in VENDOR-CREDIT.txt) - no full-tree clone.
  rm -rf "$VENDOR"; mkdir -p "$VENDOR"
  run_live "vendor driver bundle extract" tar --no-same-owner -xJf "$SCRIPT_DIR/vendor-drivers.tar.xz" -C "$VENDOR"
  [ -d "$VENDOR/qcacld-3.0" ] || die "vendor bundle extract failed: qcacld-3.0 missing"
  if [ ! -f "$RAW/qca_cld3_wlan.ko" ]; then
    rm -rf "$NH_SRC"; mkdir -p "$NH_SRC"
    run_live "kernel tree copy for QCACLD build" bash -c "tar -C '$KSRC' --exclude=.git --exclude=out -cf - . | tar -C '$NH_SRC' --no-same-owner -xf -"
    mkdir -p "$NH_SRC/drivers/staging/qcacld-3.0" "$NH_SRC/drivers/staging/qca-wifi-host-cmn"
    cp -a "$VENDOR/qcacld-3.0/." "$NH_SRC/drivers/staging/qcacld-3.0/"
    cp -a "$VENDOR/qca-wifi-host-cmn/." "$NH_SRC/drivers/staging/qca-wifi-host-cmn/"
    # fw-api dependency: the crDroid base tree already carries it (the
    # proven build used the in-tree copy), so only fill it in when the
    # target tree does not have it (stock-tree case).
    if [ ! -d "$NH_SRC/drivers/staging/fw-api" ]; then
      cp -a "$VENDOR/fw-api" "$NH_SRC/drivers/staging/fw-api"
      echo "fw-api filled in from vendor bundle (tree had none)"
    fi
    # V0lk3n upstream bug (proven 2026-12-09): default_defconfig enables
    # FEATURE_FRAME_INJECTION_SUPPORT, whose headers live in core/hdd/inc
    # and core/wma/inc, but Kbuild never adds HDD_INC/WMA_INC to INCS,
    # so the compile dies on wlan_hdd_frame_inject.h / wma_frame_inject.h.
    # Add both include dirs (idempotent guard: only if not already listed).
    if ! grep -qE '^[[:space:]]+\$\(HDD_INC\) \\$' "$NH_SRC/drivers/staging/qcacld-3.0/Kbuild"; then
      sed -i '/^INCS := -I \$(srctree)\/\$(WLAN_ROOT)\/inc \\$/a\ \t\t$(HDD_INC) \\' \
        "$NH_SRC/drivers/staging/qcacld-3.0/Kbuild"
      sed -i '/^ \t\t\$(HDD_INC) \\$/a\ \t\t$(WMA_INC) \\' \
        "$NH_SRC/drivers/staging/qcacld-3.0/Kbuild"
    fi
    # Low-resource safeguard (proven 2026-12-09): the kernel Makefile sets
    # --thinlto-cache-dir=.thinlto-cache, which grows a ~2 GB cache during
    # the ThinLTO module link and exhausts quota-limited disks. The cache
    # is only a speedup, so drop it for this module build (NH_SRC copy only).
    sed -i 's/ --thinlto-cache-dir=\.thinlto-cache//' "$NH_SRC/Makefile"
    mkdir -p "$NH_OUT"
    cp "$KOUT/.config" "$NH_OUT/.config"
    cp "$KOUT/Module.symvers" "$NH_OUT/Module.symvers"
    run_live "QCACLD prepare" make -C "$NH_SRC" O="$NH_OUT" "${MAKEARGS[@]}" -j"$JOBS" prepare scripts
    # ThinLTO link parallelism scaled to RAM/cores with a safe cap:
    # serial codegen peaks ~1.4 GB, so allow 1 job per 2 GB RAM,
    # never more than the core count, never more than 4, at least 1.
    # (Uncapped parallel ThinLTO died with SIGBUS on 8 GB machines.)
    LTO_JOBS=$(awk '/MemTotal/ {print int($2/2097152)}' /proc/meminfo)
    [ "$LTO_JOBS" -gt "$(nproc)" ] && LTO_JOBS=$(nproc)
    [ "$LTO_JOBS" -gt 4 ] && LTO_JOBS=4
    [ "$LTO_JOBS" -lt 1 ] && LTO_JOBS=1
    say "QCACLD ThinLTO link jobs: $LTO_JOBS (scaled to RAM/cores, safe cap 4)"
    run_live "QCACLD wlan.ko compile + LTO link" make -C "$NH_SRC" O="$NH_OUT" "${MAKEARGS[@]}" LDFLAGS_MODULE="--thinlto-jobs=$LTO_JOBS" -j"$JOBS" M=drivers/staging/qcacld-3.0 modules
    cp "$NH_OUT/drivers/staging/qcacld-3.0/wlan.ko" "$RAW/qca_cld3_wlan.ko"
  fi
  echo "patched wlan ready"
else
  note "QCACLD stage skipped (--skip-qcacld): stock wlan.ko will be packaged"
  cp "$RAW/wlan.ko" "$RAW/qca_cld3_wlan.ko" 2>/dev/null || true
fi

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
    run_live "external driver bundle extract" tar --no-same-owner -xJf "$SCRIPT_DIR/ext-drivers.tar.xz" -C "$EXT"
    touch "$EXT/.ext-bundle-extracted"
  fi
  # rtl8188eus / mt76 / rtw88 come from the bundled vendor drivers
  # (extracted in Stage 7; extract again if Stage 7 was skipped).
  if [ ! -d "$VENDOR/rtl8188eus" ]; then
    rm -rf "$VENDOR"; mkdir -p "$VENDOR"
    run_live "vendor driver bundle extract" tar --no-same-owner -xJf "$SCRIPT_DIR/vendor-drivers.tar.xz" -C "$VENDOR"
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
    ext_make "$EUS" KCFLAGS="-fno-builtin-wcslen -Wno-parentheses-equality -Wno-enum-conversion -Wno-declaration-after-statement" CONFIG_RTL8188EU=m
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
  $LLVM_STRIP --strip-debug "$ko" -o "$MODSTAGE/$base"
  "$SIGN_FILE" sha512 "$WORK/keys/signing_key.pem" "$WORK/keys/signing_key.x509" "$MODSTAGE/$base" \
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
for ko in "$MODSTAGE"/*.ko; do
  name=$(basename "$ko")
  [ "$name" = "qca_cld3_wlan.ko" ] && continue # Option B vendor overlay below, not a manual-load module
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
cp "$MODSTAGE/qca_cld3_wlan.ko" "$PACK/system/vendor/lib/modules/qca_cld3_wlan.ko" \
  || die "patched wlan missing for module zip Option B overlay"
chmod 644 "$PACK/system/vendor/lib/modules/qca_cld3_wlan.ko"
sort -o "$PACK/modules.tsv.new" "$PACK/modules.tsv.new"
mv "$PACK/modules.tsv.new" "$PACK/modules.tsv"
MODCOUNT=$(wc -l < "$PACK/modules.tsv")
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
grep -q 'B I L L U H U N T E R' "$AK3/anykernel.sh" || die "kernel banner name missing"
grep -q 'B I L L U H U N T E R' "$PACK/customize.sh" || die "modules banner name missing"
grep -q 'N E T H U N T E R   K E R N E L' "$AK3/anykernel.sh" || die "kernel banner line missing"
grep -q 'N E T H U N T E R   M O D U L E S' "$PACK/customize.sh" || die "modules banner line missing"
[ -f "$PACK/unload-manual.sh" ] || die "unload-manual.sh missing from module zip"
grep -q 'BH-FW-REFRESH' "$PACK/service.sh" || die "firmware mirror refresh missing in service.sh"
grep -q 'retry passes' "$PACK/unload-manual.sh" || die "unload retry-order fix missing"
grep -q '/bus/usb' "$PACK/usb-bind.sh" || die "usb-bind guard fix missing"
[ ! -e "$PACK/modules/manual/qca_cld3_wlan.ko" ] || die "QCACLD duplicate as manual module - Option B overlay only"
[ -f "$PACK/system/vendor/lib/modules/qca_cld3_wlan.ko" ] || die "patched QCACLD missing at module Option B overlay path"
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

# -------------------------------------------------------------------- report
stage "12 - Verify + report"
{
  echo "============================================================"
  echo "BilluHunter NetHunter auto-build - FINAL REPORT"
  echo "============================================================"
  echo "date: $(date -Is)"
  echo "kernel modules (stripped+signed): $MODCOUNT"
  echo "firmware files in module zip: $(find "$PACK/system/etc/firmware" -type f | wc -l)"
  echo "total build time: $(((SECONDS-BUILD_START)/60)) minutes"
  echo
  echo "Outputs:"
  for f in "$DIST/BilluHunter-NetHunter-Kernel-hotdog.zip" \
           "$DIST/BilluHunter-NetHunter-Modules-hotdog.zip" \
           "$DIST/boot-nethunter-hotdog.img"; do
    if [ -f "$f" ]; then
      echo "  $(basename "$f")"
      echo "    size: $(stat -c%s "$f") bytes"
      echo "    md5:  $(md5sum "$f" | awk '{print $1}')"
    else
      echo "  $(basename "$f") - not built (see notes above)"
    fi
  done
  echo "============================================================"
} > "$DIST/build-report.txt"
cat "$DIST/build-report.txt"
say ""
say "BUILD COMPLETE - outputs in $DIST"
# Completion sound/notification (best effort, never fatal)
printf '\a' >&3 2>/dev/null || true
command -v notify-send >/dev/null 2>&1 && notify-send "BilluHunter NetHunter" "BUILD COMPLETE - outputs in $DIST" 2>/dev/null || true
