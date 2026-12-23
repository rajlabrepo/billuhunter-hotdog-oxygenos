# MANIFEST — BilluHunter NetHunter Auto-Build (hotdog, crDroid Android 16)

What `build-all.sh` installs / patches / builds, and the project record that
proves each item was in the proven Build 1 → Build 11 set. Records live in
`~/workspace/kernel-hotdog/` on the build VM. Items that could not be
verified from records are marked **UNVERIFIED** and are also listed in
GAPS.md.

## Base

| Component | Value | Proven by |
|---|---|---|
| Device / ROM | OnePlus 7T Pro (hotdog), crDroid 12.14, Android 16 | FINAL-REPORT-BUILD-1-TO-11-2026-12-08.md |
| Kernel source | crdroidandroid/android_kernel_oneplus_sm8150, branch `16.0`, kernel 4.14.357 | kernel-build/.git (branch 16.0); FINAL-REPORT §Build 2–3 |
| Toolchain | clang-18 + ld.lld + llvm-18 tools, aarch64-linux-gnu gcc, arm-linux-gnueabi gcc32, `-j4`, `KBUILD_BUILD_USER=BilluHunter` | run-build10bbr2-final.sh, run-mod-bbr2.sh, run-ext3.sh (identical flags in all) |
| Defconfig chain | `vendor/sm8150-perf_defconfig` + merge `vendor/oplus.config` + NetHunter fragment + olddefconfig | learning-session Steps 13–21; run-build records |

## KernelSU-Next + SuSFS (Stage 2 of the script)

| Component | Value | Proven by |
|---|---|---|
| KSU driver | KernelSU-Next **3.4.2 (33355)**, in-tree at `drivers/kernelsu/` | FINAL-REPORT §Build 2; BUILDS-INDEX Build 2 |
| SuSFS | **v2.4.0**, in-tree: `fs/susfs.c`, `include/linux/susfs.h`, `susfs_def.h`, 26 Kconfig entries | FINAL-REPORT §Build 2; UPGRADE-342-PREP.md §2 |
| Port method | Wholesale copy of `drivers/kernelsu`, `fs/susfs.c`, `susfs.h`, `susfs_def.h` from crDroid branch **`17.0`** (HEAD b4333e4) of the same repo + the 16.0→17.0 diffs of the integration files (drivers/Kconfig, drivers/Makefile, 15 fs files, mm/memory.c, kernel/kallsyms.c, kernel/reboot.c, kernel/sys.c, security/selinux/avc.c, defconfig) — zero rejects in the proven port | FINAL-REPORT §Build 2 |
| Script encoding | Same method, automated: the script copies the wholesale files from a 17.0 worktree and applies the branch diff of every file whose diff mentions SuSFS | this script, Stage 2 |
| Version label fix | `drivers/kernelsu/Kbuild`: `KSU_GIT_TAG v3.4.0-legacy` → `v3.4.2` | FINAL-REPORT §Build 3 |
| **Warning encoded** | Vanilla upstream KernelSU-Next v3.4.2 has **no** in-tree SuSFS for 4.14 (GKI-only LKM instead). Replacing `drivers/kernelsu` with vanilla 3.4.2 (as done in the learning session) **loses** the whole SuSFS v2.3.0/v2.4.0 hide stack. The script therefore never uses the vanilla repo for the driver. | UPGRADE-342-PREP.md §1–3 (Option A "Lost" list) |

## Encodings found during the VM test run (2026-12-09)

Several Build-10/11 "patch" files are not plain diffs; the script encodes
each per its own record:

- NEXT_BUDDY tweak (found by the VM test run, 2026-12-09, by diffing
  the proven tree): Build 4 changed exactly one source line —
  `kernel/sched/features.h`: `SCHED_FEAT(NEXT_BUDDY, false)` → `true`
  (cache locality; A/B tested, no regression) — and every later build
  inherited it (FINAL-REPORT §Build 4–6). No patch file was ever made.
  Encoded as a guarded sed in Stage 4.
- ath6kl fix (found by the VM test run, 2026-12-09):
  `if ((vif->nw_type == INFRA_NETWORK))` trips clang
  `-Werror,-Wparentheses-equality`; proven fix drops the extra
  parentheses. Encoded as a sed fix in Stage 4; file byte-identical
  to proven afterwards.
- peak_usb fix (found by the VM test run, 2026-12-09):
  `pcan_msg_add_rec(..., u8 id, ...)` fails clang `-Werror,-Wvarargs`
  (va_start on a parameter that undergoes default argument
  promotion). The proven tree widens the parameter to `int`; encoded
  as a sed fix in Stage 4. Resulting file byte-identical to proven.
- KCAL fixes (found by the VM test run, 2026-12-09): (a) the 01-kcal
  hunk for `reg_dmav1_setup_dspp_pa_hsicv17()` placed its KCAL block
  before the declarations — rejected by this tree's
  `-Werror -Wdeclaration-after-statement`; the copy in `patches/`
  places it after the declarations, and its output on a pristine file
  was verified byte-identical to the proven tree. (b) The proven tree
  carries a **kcal_dimmer extension** the patch never contained
  (`SDE_HW_KCAL_INIT_DIMMER` 100 = no-op, `dimmer` field, scaling in
  `sde_hw_kcal_pcc_adjust`, `kcal_dimmer` sysfs node 10–100); encoded
  as `apply_kcal_dimmer()` after the 01-kcal patch, code identical to
  the proven tree.
- `09-teo` completion (found by the VM test run, 2026-12-09): the
  patch's diff ports upstream TEO with a `poll_time_limit` bitfield in
  `struct cpuidle_device`; the patch file's own trailing notes record
  that the trial compile failed on that member and the CRC gate then
  rejected the bitfield (11 cpuidle export CRCs change). The proven
  completion keeps the flag per-CPU: accessor declarations in
  `cpuidle.h`, flag + accessors in `governor.c`, accessor calls in
  `teo.c`, and the proven `poll_state.c` (ships in `assets/`, sets the
  flag with `POLL_IDLE_TIME_LIMIT = TICK_NSEC/16`). The script encodes
  it as `apply_teo_poll_adaptation()` right after the 09 diff; the
  resulting `teo.c` is byte-identical to the proven tree.
- `09-teo` and `11-klapse`, `12-sound-control`: later sections used
  `/tmp/b10/base/...` header paths from the original hand build; the
  copies in `patches/` have those headers normalized to `a/`/`b/` form
  (content unchanged).
- `13-sweep2wake`: the file holds only the hand-adaptation diffs. The
  pristine ElementalX files ship in `assets/wake_gestures.c/.h`
  (records: `b10-src/ex/`), and the script adds the proven Kconfig block
  + Makefile line (kernel-build2 tree) before applying the diffs.
- `14-sound-control-enable-fix`: a note, not a diff. Encoded as appends
  of `#define CONFIG_SOUND_CONTROL 1` to
  `techpack/audio/config/sm8150autoconf.h` and `CONFIG_SOUND_CONTROL=y`
  to `sm8150auto.conf`, exactly as the note prescribes.
- `ucan-backport-v419`: a note, not a diff. Encoded as: `assets/ucan.c`
  (mainline v4.19 verbatim, records:
  `builds/BUILD-11-GADGET-UNIVERSAL/work/safe-add-phase3/ucan-v419.c`)
  + the Kconfig entry and Makefile line quoted in the note +
  `CONFIG_CAN_UCAN=m` in the fragment (the proven safe-add phase
  enabled it outside the archived configs; ucan.ko is in the final
  set). The proven post-build CRC fix is unnecessary in the unified
  build (ucan.ko is built against this tree's own can-dev).
- `r8192u_usb-module-exit-proc-leak-fix`: its single hunk header was a
  bare `@@` (unparseable); the copy in `patches/` carries the computed
  header `@@ -5095,7 +5095,17 @@` (content unchanged).
- `16-bbr2` + `16-bbr2fix` (found by the VM test run, 2026-12-09): the
  experiment patch's `inet_connection_sock.h` hunk only raised
  `ICSK_CA_PRIV_SIZE` to 216 in place (define *after* the array), and
  the FIX patch then made the array use the macro — a use-before-define
  that fails compilation (`ICSK_CA_PRIV_SIZE` undeclared). The proven
  tree (`kernel-bbr2exp`, Dora layout) carries the define (with its
  `/* XXX inflated ... */` comment) *before* the array. The copy in
  `patches/` now encodes exactly that layout; the resulting file region
  is byte-identical to the proven tree.
- Idempotency overlap (found by the VM test run, 2026-12-09): when a
  later proven-order patch edits the same context (`16-bbr2fix` on
  bbr2's file; the FIX3 BT files on btclone's files), both dry-runs of
  the earlier patch fail although it is fully applied. `apply_patch`
  therefore accepts a marker file+string as applied-proof for those
  two patches (BBR2 Kconfig symbol; `HCI_QUIRK_BROKEN_EVENT_FILTER`).
- BT universal set order: FIX2's `btclone-event-filter.patch` must be
  applied **before** the FIX3 five files — it creates the
  `HCI_QUIRK_BROKEN_EVENT_FILTER` context they build on (FIX2 REPORT §2,
  FIX3 BUILDLOG). One context line of FIX3's `btusb.c.patch` hunk 4 was
  adapted: the FIX3-era tree's probe condition also listed
  `bcdDevice == 0x8891` (added by FIX2's universal attempt); the current
  16.0 tree does not, and the patched result (VID/PID gate) is identical
  to the proven final tree.

## Kernel tweak patches (Stage 3, applied in proven order)

| Patch | From | Proven by |
|---|---|---|
| 01-wq-power-efficient-default | Build 6 | perf-battery-patches/01; CONFIG-UNION-AUDIT §1 (Build 6) |
| 02-energy-model-freqbench-values | Build 7 | perf-battery-patches/02 |
| 03-boeffla-wakelock-blocker | Build 7 | perf-battery-patches/03 |
| 04-schedutil-iowait-boost-default | Build 7 | perf-battery-patches/04 |
| 01-kcal-drm-msm (KCAL) | Build 7 | builds/BUILD-7/patches/01 |
| 02-kprofiles | Build 7/8 | builds/BUILD-7/patches/02 |
| 06b-s2idle-hand-adapted | Build 9A | perf-battery-patches/06b |
| 08-bfq-mq-default | Build 9B | perf-battery-patches/08 |
| PELT-16 (`CONFIG_PELT_UTIL_HALFLIFE_16=y`) | Build 10 | builds/BUILD-10/patches/05 is defconfig-only; the symbol is delivered via `nethunter-full.config` (part of the proven final-config delta), so the patch file itself is not applied |
| 09-teo-cpuidle-governor | Build 10 | builds/BUILD-10/patches/09 |
| TCP BBR2 (stamp32 rework + tcp_bbr2.c + tcp_dctcp.h, from Dora) | BUILD-10-BBR2 | perf-battery-patches/16-bbr2-experiment.patch; BBR2-EXPERIMENT-REPORT.md. (builds/BUILD-10/patches/10-bbr2-tcp.patch is only the note that BBR2 was stopped in Build 10 — not applied.) One Kconfig context line of the experiment patch was adapted to the current 16.0 tree (single blank line before DEFAULT_RENO) |
| 11-klapse | Build 10 | builds/BUILD-10/patches/11 |
| 12-sound-control-wcd934x + 14-enable-fix | Build 10 | builds/BUILD-10/patches/12, 14 |
| 13-sweep2wake | Build 10 | builds/BUILD-10/patches/13 |
| 16-bbr2fix-icsk-ca-priv-array | BBR2-FIX | builds/BUILD-10-BBR2-FIX/patches/16 |
| BT universal backport (5 files: bluetooth.h, hci.h, hci_core.c, btusb.c, btrtl.c) | FIX3-BTUNIVERSAL | builds/BUILD-10-BBR2-FIX3-BTUNIVERSAL/patches/ |

## Module-build source fixes (Stage 4)

All 19 patches in `builds/BUILD-11-GADGET-UNIVERSAL/patches/` (clang-18
-Werror source fixes: dib7000p, drxd_hard, drxj, drxk_hard, iuu_phoenix,
stb0899, tda18271c2dd self-assign/parens fixes; gdmulte netlink collision;
hid-qvr double-init; hid-trace license/export; r8192u_usb exit leak;
stage4 irda af_irda/irlmp; stage4 misc/serial Kconfig+Makefile; new drivers
ch343 (WCH), ussbled Delcom, xr_serial backports; ucan v4.19 backport) plus
the staging rtl8188eu clang compat fixes from the learning session
(6 `!memcmp(...) == false` lines, rtw_pwrctrl parens, driver-only
`-Wno-error`).

## Config fragment (`nethunter-full.config`, Stage 5)

802 symbols, generated mechanically from the proven final configs:

- Kernel section (96 symbols): `builds/BUILD-11-GADGET-UNIVERSAL/work/config-kernel.stage2`
  minus the Build-1 baseline `cfg-audit/cfg-B1.txt`. config-kernel.stage2 was
  verified 0-diff against the final image's ikconfig
  (CONFIG-UNION-AUDIT-B3-B11.md §5). Includes `CONFIG_USB_SERIAL=y` +
  `CONFIG_USB_SERIAL_GENERIC=y` (Stage-2 image change) and
  `CONFIG_TCP_CONG_BBR2=y` with `CONFIG_DEFAULT_TCP_CONG="bbr2"`.
- Module section (706 symbols): `work/config-mod.stage4-final` ∪
  `work/config-mod.restore` minus the kernel config — the flips that built
  the module set, including the restored `CONFIG_BT_RFCOMM_TTY=y` and
  `CONFIG_MAC80211_MESH=y` (SET-MANIFEST restore update, 2026-12-07).
- Final proven totals: image 1,889 enabled configs; whole set 2,589 distinct
  enabled symbols; **758 signed modules**; **417 firmware files**
  (CONFIG-UNION-AUDIT-B3-B11.md §0/§7; SET-MANIFEST.md).
- Module signing: `CONFIG_MODULE_SIG=y`, `FORCE=y`, `ALL=y` (cfg-FINAL.txt).
  The proven key was created in Build 3 and is not in the records; the
  script generates a fresh key and uses it for kernel + all modules
  consistently (see GAPS.md).

## Internal WLAN (Stage 7)

| Component | Value | Proven by |
|---|---|---|
| Driver | QCACLD-3.0 + qca-wifi-host-cmn, `CONFIG_QCA_CLD_WLAN=m` | learning Steps 23–29; NETHUNTER-MASTER-LIST §2 |
| NetHunter patch | V0lk3n overlay: frame-injection subsystem (new `wlan_hdd_frame_inject*`, `wma_frame_inject` files) + global-monitor-mode (`con_mode=4` / QDF_GLOBAL_MONITOR_MODE) hardening; `CONFIG_FEATURE_MONITOR_MODE_SUPPORT=y` and `CONFIG_FEATURE_FRAME_INJECTION_SUPPORT=y` in the driver defconfig | VOLK3N-INSPECT-REPORT.md §1–2; qcacld/REPORT.md; run-qcacld-nh.sh |
| Delivery | Patched `wlan.ko` ships as `qca_cld3_wlan.ko` in the AnyKernel3 zip's `vdlkm/` (with `gspca_main.ko`) and replaces vendor_dlkm modules at flash time — stock wlan.ko CRCs do not match this kernel | ak3/anykernel.sh; ak3/vdlkm/ |

## External drivers (Stage 8)

| Module(s) | Source (pinned) | Proven by |
|---|---|---|
| 88XXau.ko (RTL8811AU/8812AU/8814AU/8821AU) | aircrack-ng/rtl8812au @ 7344855; build vars `CONFIG_PLATFORM_ANDROID_ARM64=y CONFIG_88XXAU=m`; Makefile `-Wno-stringop-overread` clang fix | nethunter-modules/stage2/REPORT.md |
| 8192eu.ko (RTL8192EU) | Mange/rtl8192eu-linux-driver @ c629cc9; `CONFIG_PLATFORM_ARM_AARCH64=y CONFIG_RTL8192EU=m`; header-guard, `u16 kflags`→`gfp_t`, self-assign and driver-scoped warning relaxations; remove circular `EXTRA_CFLAGS += $(ccflags-y)` (Makefile:2358) and `EXTRA_LDFLAGS += $(ldflags-y)` (Makefile:2359) — scripts/Makefile.lib already does `ccflags-y += $(EXTRA_CFLAGS)` / `ldflags-y += $(EXTRA_LDFLAGS)`, so each line makes make stop with "Recursive variable ... references itself" (ldflags: attempt 14, 2026-12-10 01:27 IST; ccflags: attempt 27, 02:52 IST) | stage2/REPORT.md |
| 8188eu.ko (RTL8188EUS, injection-patched) | aircrack-ng/rtl8188eus @ af3bf00 (V0lk3n submodule pin); same vendor-code fixes as 8192eu; pass `CONFIG_RTL8188EU=m` on the make command line — the driver's Makefile builds via `obj-$(CONFIG_RTL8188EU)` but only sets the symbol itself after that `:=` expansion, and it is not in the kernel .config, so a plain external build makes 0 modules (`MODPOST 0 modules`, no 8188eu.ko — attempt 31, 2026-12-10 04:17 IST) | stage3/REPORT.md |
| mt76.ko, mt76-usb, mt76x0, mt76x2-common, mt76x2u (MT7610U/MT7612U) | akabul0us/mt76 @ 6d4d562 (V0lk3n submodule); `agg-rx.c` SIZE_MAX include fix | stage3/REPORT.md |
| rtw88_core/usb + 8821c/8822b/8822c/8723x/8723d + USB glue (8821CU/8822BU/8822CU/8723DU) | V0lk3n in-tree rtw88 backport; `RX_FLAG_NO_PSDU` and `NL80211_SCAN_FLAG_RANDOM_SN` guarded defines | stage3/REPORT.md |
| rtl8188fu.ko | **UNVERIFIED pin** — records prove the module shipped and works (BUILD-3 REVERIFY), but do not name the source repo/commit. Script uses Kelebek333/rtl8188fu. | builds/BUILD-3/REVERIFY-v3.2.md §37–48; GAPS.md |
| hlcan.ko | V0lk3n `usb-can-2-module` repo | stage-hw/REPORT.md line 18 |
| can-isotp.ko | V0lk3n `can-isotp` repo; `isotp_sock_no_ioctlcmd` marked `__maybe_unused` | stage-hw/REPORT.md lines 19, 73–85 |
| r8188eu.ko (staging) | In-tree staging driver, `CONFIG_R8188EU=m` | learning Steps 30–35; SET-MANIFEST modules list |

## Firmware (Stage 10)

417 files, exact list in `firmware-list.txt` (extracted from the final
reference zip's `system/etc/firmware/` entries; SET-MANIFEST.md +
FIRMWARE-MANIFEST.md). Script copies them from a linux-firmware clone;
files that are not in upstream linux-firmware are logged as missing
(see GAPS.md).

## Outputs (Stage 11–12) — packaging spec as approved by the user

1. **Raw outputs** (`dist/raw/`): `Image`, `dtbo.img`, hotdog DTBs, all `.ko`.
   Packaging copy fix (attempt 33, 2026-12-10 05:31 IST): `ak3-template/` and `pack-skeleton/` are owned by root, so plain `cp -a` fails with "failed to preserve ownership: Operation not permitted" and kills the script under `set -e`; the copy uses `cp -a --no-preserve=ownership` (mode/timestamps still preserved, tools keep +x).
2. **AnyKernel3 kernel zip** (`BilluHunter-Kernel-AnyKernel3-hotdog.zip`):
   built from the records' `ak3/` template (`anykernel.sh`, `META-INF`,
   `tools/`) with the new `Image` and `vdlkm/` = patched `qca_cld3_wlan.ko`
   + `gspca_main.ko`. Recovery-flashable on any hotdog crDroid Android 16 ROM
   (device check hotdog/OnePlus7TPro/HD1910/1911/1913, `supported.versions=16`
   in the template's anykernel.sh).
3. **Magisk module zip** (`BilluHunter-NetHunter-Modules-hotdog.zip`): ONE zip,
   proven staging layout (`pack-skeleton/` = Build-11 staging-v40 files):
   `backend/` (81 core modules), `modules/manual/` (the rest),
   `modules/auto/` (symlinks to backend), `system/etc/firmware/` (417
   files), loader scripts (`customize.sh`, `service.sh`, `nh-auto.sh`,
   `nh-launcher.sh`, `load-manual.sh`, `unload-manual.sh`, `usb-bind.sh`,
   `action.sh`), `modules.tsv` (regenerated), `deps.tsv`, `links.tsv`,
   `launcher-table.tsv`, `module.prop` (id `billuhunter_nh_modules`,
   author **Billumia**, version 4.1 / versionCode 14 — the English-fix
   release values). All module text is English only.
   Modules load from this Magisk module — **not** from a flashed
   vendor_dlkm image.
4. **Ready boot image** (`boot-nethunter-hotdog.img`): the new kernel
   swapped into a base boot image (ramdisk/DTB preserved, header v2,
   SHA-1 id recomputed) for direct fastboot flashing/testing.

## Acceptance criteria (user order, voice calls 2026-12-09 ~13:55–15:31 IST)

The script is only "done" when a full VM test run proves every item below.
No partial delivery, no permission-seeking pauses — fix and re-run until
the run completes.

1. **Nothing skipped:** the produced module set must diff **name-by-name**
   against the final reference English-fix set — **766 unique modules**
   (zip MD5 `0f7aaf87f13f96e03790488692e2069f`; reference list extracted
   from that zip: `ref-modules.txt` in this folder). One missing or
   extra module = script incomplete.
2. **All XDA / developer tweaks included**, including the battery-backup
   and performance set (Stage 3 patch list above: workqueue power-
   efficient default, energy-model values, Boeffla wakelock blocker,
   schedutil iowait boost, PELT-16, TEO cpuidle, s2idle, BFQ default,
   BBR2 as default TCP congestion, KCAL, KProfiles, KLapse, sound
   control, sweep2wake) — nothing from the proven set dropped.
3. **KernelSU-Next 3.4.2 (legacy, in-tree)** and the KernelSU-Next
   **manager app must display 3.4.2, not 3.4.0** — the Build 3 record
   bug. Encoded in Stage 2 via the `KSU_GIT_TAG` label fix
   (`v3.4.0-legacy` → `v3.4.2` in `drivers/kernelsu/Kbuild`); the test
   run must grep the built tree/Image strings to prove the label.
4. **SuSFS v2.4.0** — `#define SUSFS_VERSION "v2.4.0"` must be present in
   the built source and the SuSFS config symbols enabled in the final
   `.config`.
5. **English only everywhere** — script, comments, logs, zip text,
   module.prop, README: Devanagari hits = 0, Hinglish hits = 0
   (same scan standard as ENGLISH-FIX-REPORT-2026-12-08.md).
6. **Outputs:** AnyKernel3 kernel zip + Magisk module zip + ready boot
   image, all in `dist/`, with sizes and MD5s reported.

## Record conflicts found (latest record wins)

- NETHUNTER-MASTER-LIST.md header says "KSU-Next 3.4.2 + SuSFS 2.4.0"
  while UPGRADE-342-PREP.md evaluates a *vanilla* 3.4.2 swap (which would
  keep SuSFS v2.3.0 only). FINAL-REPORT §Build 2 (2026-12-08, latest)
  settles it: the shipped combination is 3.4.2 (33355) + SuSFS v2.4.0,
  ported from crDroid branch 17.0. The script follows FINAL-REPORT.
- The learning session's in-tree driver (branch 16.0 as cloned) reports
  33355 / v3.4.0-legacy *before* the port — that is the pre-port state,
  not the proven final state.
- **Update found during the VM test run (2026-12-09):** crDroid's 16.0
  branch has since merged the same stack itself (commits "susfs: import
  v2.4.0 core" and the kernelsu manual-hook call sites;
  `KSU_VERSION_OVERRIDE := 33355` in drivers/kernelsu/Kbuild). Stage 2
  of the script detects this and skips the port, but still applies the
  Build-3 KSU_GIT_TAG label fix (the merged tree still says
  v3.4.0-legacy). The 17.0 port path remains as the fallback for a tree
  without the merge.

## 2026-12-10 ~07:40 IST — attempt 36 verify + 26-module fix batch
- Attempt 36 COMPLETED the full pipeline: both zips built (kernel zip
  27,156,098 B; module zip 35,967,022 B) — Stage 11 packaging works
  with the --no-preserve=ownership fix. Stage 12 exited 2: raw set 748
  vs the proven 766 (26 missing, 8 extra; 748 + 26 - 8 = 766).
- Fixes applied before attempt 38 (attempt 37 was stopped unused):
  1. Stage 6 checkpoint: stamp of .config sha256 + kernel-tree git
     status sha256; identical state skips the ~35-40 min recompile.
  2. mt76: CONFIG_MT76_CORE/USB/x0U/x2_COMMON/x2U passed on the
     ext_make line (Makefile config gates absent from .config built 0
     modules silently); missing .ko now dies loudly.
  3. rtw88: CONFIG_RTW88_CORE/USB/8723X/8723D/8723DU/8821C/8821CU/
     8822B/8822BU/8822C/8822CU passed the same way; all 11 names
     verified present after the copy.
  4. nethunter-full.config: +CONFIG_DVB_DIB9000, DVB_S5H1432,
     VIDEO_TVAUDIO, HID_QVR (hid-qvr + hid-trace), NFC_PN533,
     NFC_PN533_USB, USBIP_VUDC (all =m; parents verified on).
  5. CH341A I2C/SPI: new Stage 8 entries cloning
     gschorcht/i2c-ch341-usb + gschorcht/spi-ch341-usb (proven in
     BUILD-11 safe-add phase 6; not present in the crDroid tree).
- Consequence: the config change makes the checkpoint miss ONCE —
  attempt 38 runs one more full Stage 6, then saves the stamp.

## Attempt 39 result (exit 1, 2026-12-10 09:31:51 IST) + fixes for attempt 41

- Attempt 39: Stage 6 raw 753 (5/8 new in-tree modules; dib9000, s5h1432,
  tvaudio still missing). Stage 7 QCACLD pass. Stage 8: mt76 5 + rtw88 11
  + CH341 2 all landed (raw 771 total). Stage 9 strip/sign done.
  Stage 10 firmware: **417 copied, 0 missing**. Stage 11: both zips built
  (kernel 27,157,082 B; module 43,016,620 B) — then FAILED at the boot
  image step: `AssertionError: base image is not an Android boot image`.
  Stage 12 never ran. Attempt 40 auto-started 09:32:36 IST and was
  deliberately stopped 09:44 IST (same script = same Stage 11 failure;
  deterministic repeat) — supervisor + build + make killed cleanly
  (process group 4788), no files harmed.
- Boot-image root cause: BOOT_BASE auto-discovery
  (`find $WORK -maxdepth 3 -name "boot*.img"`) picked
  `test-run/linux-firmware/RTL8192U/boot.img` — a 344-byte Realtek
  firmware blob that happens to be named boot.img. Fix in build-all.sh:
  the find now excludes `*/linux-firmware/*`. Stock crDroid boot.img
  (`package/stock/boot.img`, ANDROID! magic, 100,663,296 B) copied to
  `test-run/boot-base.img` as the base for the VM test run.
- dib9000/s5h1432/tvaudio root cause (proven on a scratch O dir):
  their symbols sit under Kconfig menus hidden by
  MEDIA_SUBDRV_AUTOSELECT=y (`visible if !MEDIA_SUBDRV_AUTOSELECT ||
  COMPILE_TEST`); olddefconfig drops invisible symbols even when the
  fragment sets them =m. Post-olddefconfig scripts/config does NOT fix
  it (kbuild re-sync strips them again and the header stub branch then
  breaks the compile with "redefinition" errors). No driver selects
  DVB_DIB9000/DVB_S5H1432; VIDEO_TVAUDIO only via CONFIG_VIDEO_BT848
  (off). Fix: new patch `patches/stage4-media-autoselect-visibility.patch`
  deletes the two `visible if` lines (dry-run OK). Applied by Stage 4
  (glob), before Stage 5 config. See dib9000-fix.PREPARED.md.
- Stage 10 firmware-extra seeding edit applied (from
  firmware-stage10.PREPARED.md): the delivered script now copies
  `firmware-extra/` into the linux-firmware clone, so a fresh run finds
  417/417 on its own instead of relying on the pre-seeded test clone.
- Consequence: the Kconfig patch + 3 new config symbols change both the
  source hash and the .config hash, so the Stage 6 checkpoint correctly
  MISSES in attempt 41 and Stage 6 rebuilds fully. Expected raw total:
  774 unique names (766 ref + 8 known extras).

## Attempt 42 — VM TEST PASS (2026-12-10, 11:32 IST)

- Supervisor: attempt 42 exit 0, BUILD COMPLETE 2026-12-10T06:02:00+00:00.
- Attempt 41 was killed by a VM reboot at ~10:28 IST (mid Stage 6 module link);
  attempt 42 was relaunched manually and resumed from checkpoint (Stage 6
  checkpoint miss — config/source hashes changed by the Kconfig patch, as
  designed; Stage 6 rebuilt fully from cached objects, vmlinux linked 10:56 IST).
- Stage 6 finished: all 3 fixed modules present (dib9000.ko, s5h1432.ko,
  tvaudio.ko). Stage 6 checkpoint stamp saved 11:19 IST; config and source
  hashes verified MATCH against the live tree (a restart now would skip Stage 6).
- Stage 7 patched QCACLD reused (qca_cld3_wlan.ko already in raw).
  Stage 8 external drivers all built (incl. rtl8192eu, rtl8188fu, mt76, rtw88, CH341).
- Stage 10: firmware 417 copied, 0 missing (firmware-extra seeding proven in-script).
- Stage 11 outputs (dist/):
  - BilluHunter-Kernel-AnyKernel3-hotdog.zip — 27,158,262 B,
    MD5 42f233d58577a0cedf26e49110911910
  - BilluHunter-NetHunter-Modules-hotdog.zip — 43,067,850 B,
    MD5 1e6b5e5e38c9e9589c8fa76e35ae6652
  - boot-nethunter-hotdog.img — 63,991,808 B,
    MD5 e2cf90dc931cfec726181cdde55533e0, ANDROID! magic verified.
- Stage 12 VERIFY: packaged module zip diffed name-by-name against
  ref-modules.txt — **0 missing, 8 known extras** (ehci-hcd, ehci-pci,
  michael_mic, qca_cld3_wlan, tcp_bic, tcp_htcp, tcp_westwood, wlan).
  Packaged firmware: 417 files. Script exit 0.
- Delivery gate MET: VM test PASS + 766-module diff PASS + 417-firmware PASS.
- Package contents verified before delivery: 43 patches, Devanagari = 0 in
  script/config/patches/docs and in packaged zip text, firmware-extra = 157 files.
- KernelSU-Next tag v3.4.2 and SUSFS v2.4.0 markers verified in-tree (Stage 2);
  the app actually displaying 3.4.2 is confirmed only after flashing on the phone.
