# OxygenOS 12.1 F.22 hotdog — Advance Gap Research (2026-12-24)

No build/flash was run. Sources: local `workspace/oxygenos-hotdog/` script+MANIFEST/GAPS,
recovery notes, GitHub API reads of OnePlusOSS at commit
`180d787684d5965be5145bcfbf666ed427b4ea18`, web search (XDA/AOSP).
PROVEN = read directly from code/tree/record. UNVERIFIED = not yet proven.

## 1. Kernel source
- PROVEN: Only OOS 12.1 branch is `oneplus/sm8150_s_12.1_op7pro`; no F.22 branch/commit.
  Latest commits are July-2023 snapshot syncs H.28/H.33/H.40 (GM1911 = 7 Pro).
  H.33->H.40 diff = 1 file (`drivers/power/oplus/oplus_vooc.c`, -3 lines).
- PROVEN: Tree at 180d7876 is kernel 4.14.180 (Makefile), hotdog DTS present
  (18821 camera-hotdog, 18857 project dir).
- UNVERIFIED: exact F.22 source equivalence. H.40 is newest common sm8150 source,
  NOT F.22-exact. Pin decision + record wording needed from Sir.
- Script gate PROVEN: `build-oxygenos.sh` exits code 2 until OOS_KERNEL_COMMIT set.

## 2. Toolchain
- PROVEN (tree `build.config.common/aarch64`): stock build used AOSP
  `clang-r377782c` (Mar 2020 prebuilt, clang 10/11 era), ld.lld,
  CROSS_COMPILE `aarch64-linux-androidkernel-`, GCC prebuilt
  `aarch64-linux-android-4.9`.
- Other-Muse-reported (not re-verified here): F.18 stock boot compiler clang 10.0.7.
- PROVEN (script): pinned clang/LLD 18.1.3 + GCC 13.3.0, no system compiler.
- UNVERIFIED: clang 18 compiles 4.14.180 tree. Old tree + new clang = likely
  -Werror failures (same class as stage-4 fixes). Small compile test required
  before full build; fallback = pin AOSP clang-r377782c + gcc-4.9 in script
  (exact stock toolchain) if clang 18 fails badly. Decision after test.

## 3. Defconfig / config
- PROVEN: `arch/arm64/configs/vendor/sm8150-perf_defconfig` exists (994 lines),
  LOCALVERSION=-perf, MODULE_SIG_FORCE=y, CFG80211=y, DM_DEFAULT_KEY=y,
  USB_GADGET=y, EXT4/F2FS encryption on.
- **SCRIPT BUG (PROVEN)**: Stage 5 merges `arch/arm64/configs/vendor/oplus.config`
  — that file does NOT exist in OOS tree (checked full tree listing, 71,716 paths).
  Merge will fail. Fix: drop oplus.config merge or replace with OOS equivalent
  (none found; OplusKernelEnvConfig.mk is make-env, not config fragment).
- PROVEN: nethunter-full.config = 830 lines (626 =m, 174 =y), crDroid-proven set.
- UNVERIFIED: every CONFIG survives olddefconfig on 4.14.180 (symbols renamed/
  missing between .180 and .357). Final .config assert needed for
  KSU/SUSFS/HID/BT_RFCOMM/CAN/USB gadget/BBR2 before compile.

## 4. QCACLD
- **PROVEN: QCACLD is NOT in OnePlusOSS tree** (no qcacld/cld3/host-cmn path in
  full tree; techpack/ is only stub). Stock wlan driver source was never
  published in this repo; stock module ships in vendor
  (`/vendor/lib/modules/qca_cld3_wlan.ko`, other-Muse F.18 report).
- PROVEN: script bundles V0lk3n QCACLD-3.0 + host-cmn in vendor-drivers.tar.xz,
  proven against crDroid 4.14.357.
- UNVERIFIED: that overlay compiles/works against 4.14.180 (CFG80211 API drift
  .180->.357), monitor/injection on OOS, symbol/CRC match. Biggest risk, last step.
- **SCRIPT BUG (PROVEN)**: ak3-template/anykernel.sh installs wlan module to
  vendor_dlkm; OOS F.18 super has NO vendor_dlkm (other-Muse report).
  Fix: install to vendor (logical partition in super) or module-zip overlay;
  F.22 layout still UNVERIFIED (only F.18 evidence).

## 5. KernelSU-Next + SUSFS
- PROVEN (MANIFEST): crDroid method = wholesale copy drivers/kernelsu +
  fs/susfs.c/headers from crDroid 17.0 branch + SUSFS-mentioning integration
  diffs; KSU-Next 3.4.2 (33355), SUSFS v2.4.0; vanilla upstream has no 4.14
  in-tree SUSFS.
- **SCRIPT BUG (PROVEN)**: Stage 2 fetches branch `17.0` from `origin`
  (= OnePlusOSS remote). OnePlusOSS has no 17.0 branch. Fix: add crDroid repo
  as second remote for donor fetch.
- UNVERIFIED: integration diff applies to 4.14.180 (fs/mm/security files drift
  vs crDroid .357). Dry-run + one-patch-one-proof needed. Legacy hooks list
  still owed by other Muse code-report.

## 6. Patches (43 in patches/)
- PROVEN: all crDroid-proven (tweak set 01-16, BT universal, stage-4 clang fixes).
- Likely apply (generic 4.14 code): wq, boeffla, schedutil, bfq, teo, bbr2,
  klapse, BT set, stage-4 media/serial/irda fixes — UNVERIFIED until dry-run.
- Risky/drift-prone: kcal (drm/msm display stack differs OOS vs crDroid),
  kprofiles, energy-model, s2idle hand-adapted, sound-control (techpack audio
  absent/stub in OOS tree — likely FAILS, needs OOS audio path check),
  sweep2wake (touch driver differs).
- Rule: dry-run all 43 on OOS tree, stop on fail, rebase smallest fix,
  no whole-file overwrite. Count pass/fail per patch in report.

## 7. Recovery stock decrypt
- PROVEN (local research): stock OOS = FBEv1/ext4, crDroid = FBEv2/f2fs,
  wrappedkey absent, metadata encryption on. Older arminask TWRP worked on
  FBEv1 custom ROM, failed stock OOS 12/F.22; OrangeFox also failed stock.
- PROVEN (DECRYPT-DEEP-RESEARCH): blob set keymaster@4.0 + gatekeeper@1.0 +
  qseecomd etc.; some trees ship keymaster@4.1 (likely OOS12 origin, unverified).
- Other-Muse-reported: F.18 fstab fileencryption=ice, key dir
  /metadata/vold/metadata_encryption, KM 4.0/GK 1.0 HALs.
- UNVERIFIED: our recovery decrypts stock F.22 data; blob match; security-patch/
  version spoof needs. Only test-boot on stock proves it. First test in order.

## 8. F.22 boot-base / ROM
- PROVEN (search): F.22 was incremental; public full OTA found is F.18
  (MP3, Dec 2022 patch). Firmware-only F.22 zip exists (98.1 MiB, other-Muse).
  XDA OOS repo thread lists signed full zips; gauss servers need aria2 since
  Sep 2024. MSM/EDL package `OnePlus_7T_Pro_HD1911_EX_11_F.22_0322.zip`
  (4.86 GB) listed by third-party site — UNVERIFIED authenticity/hash.
- Routes to boot-base: (a) F.18 full OTA boot.img (close, not F.22-exact),
  (b) MSM F.22 package extract boot.img after hash/source verify,
  (c) dump from phone after stock flash (Sir decision, MSM restore route).
- UNVERIFIED: F.22 boot hash, cmdline, ramdisk, super layout, vendor_dlkm.

## 9. Module/firmware recount
- PROVEN: ref-modules.txt 766, firmware-list 417, backend 81 — crDroid numbers.
- UNVERIFIED for OOS: module count will differ (.180 tree, missing techpack
  audio/display modules, different defconfig). Recount + name-diff after first
  compile; firmware collision-skip rule stays; module.prop still says crDroid
  text (**SCRIPT BUG**, fix to OxygenOS 12.1 F.22 wording, English only).
- ROM assert missing in anykernel.sh (device check only) — add OOS assert so
  crDroid/OOS zips never mix.

## Gap list — taiyaar / baaki / order
TAIYAAR: separate script+repo, safety stop, source branch identified, toolchain
pin, patch set, QCACLD bundle, config fragment, recovery feature set,
encryption truth (FBEv1 stock), test order.
BAAKI (order me):
1. Sir decision: pin H.40 commit 180d7876 as base (record: not F.22-exact).
2. Script fixes (no build): oplus.config merge hatana, KSU donor remote,
   ak3 vendor (not vendor_dlkm) placement, module.prop text, ROM assert.
3. F.22 boot-base + super layout proof (MSM pkg verify ya F.18 interim, label saaf).
4. Patch dry-run 43/43 on OOS tree + KSU/SUSFS integration dry-run.
5. Toolchain small compile test (clang18 vs stock clang-r377782c fallback).
6. Recovery test-boot stock decrypt proof (Sir approval, temporary).
7. Kernel compile + test-boot (Sir approval per build), .config asserts.
8. QCACLD compile/monitor/injection alag se.
9. Module/firmware recount + name diff, A-to-Z functional test twice.
Har build/flash se pehle Sir ki exact haan; kuch public nahi.
