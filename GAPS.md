# GAPS — what the one-shot script cannot (yet) reproduce from records

Honest list. Everything not listed here is encoded in `build-all.sh` from a
named record (see MANIFEST.md).

## 0. Acceptance criteria live in MANIFEST.md

The user's acceptance criteria (2026-12-09 calls) — all XDA/developer
tweaks incl. battery + performance, KernelSU-Next 3.4.2 with the manager
app displaying **3.4.2** (not 3.4.0), SuSFS **v2.4.0**, English-only
everywhere, and a name-by-name module diff against the 766-module reference
English-fix set (zip MD5 `0f7aaf87f13f96e03790488692e2069f`, reference
list `ref-modules.txt`) — are recorded in MANIFEST.md, section
"Acceptance criteria". The gaps below are the known deviations from a
perfect reproduction; anything not listed there and not met in the test
run is a script bug to fix, not a gap to accept.

## 1. Module signing key is fresh, not the proven key
The proven set is signed with a key created in Build 3
(sig_key `52:3C:22:53:…:9A:C8`, FINAL-REPORT §Build 3). The private key is
not in the records and must never be copied around. The script generates a
new key and signs the kernel + all modules with it consistently
(`CONFIG_MODULE_SIG_FORCE=y` satisfied inside this build). Consequence:
modules from this script only load on the kernel from this same script —
which is already the rule for the proven set (kernel + module zip are a
matched pair).

## 2. Firmware files not in upstream linux-firmware
The final zip carries 417 firmware files. Most come from linux-firmware,
but the records show several groups were **not** in official linux-firmware
(HTTP 404 verified during Build 11 collection: xc3028, pvrusb2, af9035,
af9015, az6007, mxl111sf, emi62 and several DVB-USB groups) and the final
pack also includes 185 files carried forward from the v3.8 set plus 13
files from a local `firmware-extra/` collection (btbcm/btintel consumer
files, MediaTek BT RAM code). The script logs every file it cannot find
into `firmware-missing.txt`. To close this gap, copy the missing files
from the Build-11 record folder (`builds/BUILD-11-GADGET-UNIVERSAL/firmware/`
+ `firmware-extra/`) into the linux-firmware clone before packing, or
accept the reduced set (only the adapters needing those files lose
function).

## 3. rtl8188fu source pin is UNVERIFIED
Records prove `rtl8188fu.ko` shipped and passed on-device checks
(BUILD-3 REVERIFY), and its firmware (`rtlwifi/rtl8188fufw.bin`) is in the
pack — but no record names the driver repo/commit. The script uses
Kelebek333/rtl8188fu as the best-known source and treats a build failure
as non-fatal (module skipped, noted in the log). The in-tree staging
alternative (`r8188eu`) is a different chip (8188EU) and is not a
substitute for 8188FU hardware.

## 4. Two-config pipeline replaced by one unified config
The proven builds used a frozen kernel build plus separate module builds
with a Module.symvers re-seed step (to keep CRCs matched while the kernel
image stayed untouched across stages). The script instead builds kernel +
all modules in ONE config (defconfig + oplus + the union fragment) and one
`make` pass. Per CONFIG-UNION-AUDIT-B3-B11.md the union config contains
every symbol of both proven configs, so the produced module set is the
same 758-module set (plus the external drivers), with internally
consistent CRCs and signatures. The one intentional difference: symbols
that were `=y` in the kernel config but `=m` in the module config
(CFG80211/NFS stack family, 17 symbols) stay `=y` — their functionality is
built into the kernel instead of shipping as duplicate modules.

## 5. QCACLD overlay drift risk
The patched QCACLD comes from V0lk3n's LineageOS-23.2-based tree. The
proven build used the same overlay on the crDroid tree (kernel-nh) and it
built and worked, but if his branch moves, the overlay copy can drift.
The script clones his `nethunter-lineage-23.2` branch at run time; the
proven clone was HEAD d5dee6f (VOLK3N-INSPECT-REPORT). If the QCACLD stage
fails, `--skip-qcacld` packages the stock wlan.ko instead (Wi-Fi works,
no injection/global-monitor patching).

## 6. Boot image needs a base
The ready boot image reuses the ramdisk + DTB of a base crDroid hotdog
boot image (the script does not build a ramdisk). Set `BOOT_BASE` to any
crDroid Android 16 hotdog boot.img. Without one, that single output is
skipped; the two zips are unaffected (the AnyKernel3 zip flashes the
kernel onto the ROM's existing boot image, which is the normal route).

## 8. Small source deltas vs the Build-11 tree that are branch drift

A file-by-file diff of the proven Build-11 tree (`kernel-build2`)
against the current crDroid 16.0 branch + this script's patches shows a
handful of 1–4 line differences that are **not** proven hand fixes —
they are the branch having moved since the Build-11 snapshot (e.g.
`tcp.c`/`tcp_cong.c` fast_ack_mode lines, wext-core/wext-priv memset
lines, cgroup freezer call args, msm-poweroff panic lines,
usb gadget composite/f_fs `opened` type). The script deliberately
keeps the current branch versions: the proven patches and tweaks are
applied on top, which is the same construction the proven builds used.
These deltas do not change the module set. The genuine proven hand
fixes found by the same diff (NEXT_BUDDY, peak_usb, ath6kl, KCAL
placement + dimmer, TEO completion, BBR2 define order) ARE encoded —
see MANIFEST.md.

## 7. On-device behaviour is not re-proven by a build
The script reproduces the proven *build*. The proven set's on-device
results (758/758 sweep, monitor capture via con_mode, RFCOMM, Kismet,
BT Arsenal) were earned by the original builds on the phone. A fresh
build from this script must still pass a test-boot before any permanent
flash — same rule as every proven build.
