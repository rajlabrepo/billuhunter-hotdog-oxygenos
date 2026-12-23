# F.22 Deep Research — This VM (2026-12-24)

Status: ANALYSIS ONLY. No build, no flash, no workflow run.
ROM: `rom/f22-full-ota.zip`, verified on this VM by direct extraction.
Extracted material: `rom/f22-extract/`, `rom/vendor-fs/`, `rom/odm-fs/`,
`rom/boot-ramdisk-fs/`, `rom/recovery-ramdisk-fs/`, `rom/manifest.txt`,
`rom/f22-stock.config`, parser `rom/tools/payload_parse.py`.

## 1. Pakka (verified on this VM)

### Package identity
- Zip MD5 `7e0fb2d337be859b88af9ab04634bf7c` (recomputed here), size 4,328,752,001.
- `payload.bin` 4,328,746,057 bytes, SHA-256
  `d128f596cc5fc735dfdf3db1e86d440cfee1faae093566a3be3bc597f01200ac`
  — exact match with the other Muse's report.
- Metadata: `version_name=HD1911_11_F.22`, ota-id
  `OnePlus7TProOxygen_14.I.22_GLO_3220_2303231815`, Android 12, OxygenOS
  V12.1, security patch 2022-12-05, build `Q.202303230244`,
  post-build `OnePlus/OnePlus7TPro/OnePlus7TPro:12/SKQ1.211113.001/Q.202303230244:user/release-keys`,
  AB OTA, `wipe=0`, pre-device `OnePlus7TPro`.
- Signed zip (SignApk, OnePlus otacert present).

### Partitions
- Payload manifest: **41 partitions**, minor_version 0 (full OTA),
  block_size 4096. No `super` image in payload; logical partitions are
  listed directly.
- Dynamic group `qti_dynamic_partitions`, size 7,511,998,464, **15 logical
  partitions**: vendor, system, product, odm, my_engineering, system_ext,
  my_product, my_stock, my_heytap, my_company, my_carrier, my_region,
  my_preload, my_bigball, my_manifest.
- **`vendor_dlkm` is ABSENT** — confirmed in manifest, dynamic group and
  fstab. F.18 andaaz is now F.22 proof.
- Extracted and SHA-256 matched against manifest: boot, recovery, dtbo,
  vbmeta, vbmeta_system, vendor, odm.
  - boot 100,663,296 B, SHA-256 `cfd2da27...f391a`, MD5 `c64404948562af1e1407b4bb6b8282e0`
  - recovery 100,663,296 B, SHA-256 `ab71ff4b...e67b`
  - dtbo 25,165,824 B (15 DTBO entries, page 4096)
  - vendor 488,243,200 B, odm 147,357,696 B
  - modem 158,363,648 B (manifest)
- **vendor and odm are EROFS** (LZ4_0PADDING), read-only by filesystem
  design, not just mount flags. fstab mounts them `ro,avb,logical,
  first_stage_mount`. AnyKernel "mount vendor rw and copy .ko" CANNOT
  work on F.22. This is the single biggest script-design fact.
- vbmeta / vbmeta_system present, AVB flags field 0 (verification not
  disabled in the images themselves), avbtool 1.1.0.

### Boot / kernel
- Boot header **v2**, page 4096, kernel 40,142,864 B, ramdisk 1,521,215 B
  (gzip), DTB 12,168,729 B in header, Android 12.0.0, patch 2022-12.
  Recovery: same kernel, ramdisk 20,489,512 B, recovery_dtbo 5,165,936 B.
- Kernel: `Linux version 4.14.180-perf+ (clang version 10.0.7 for Android
  NDK, GNU ld 2.27) #1 SMP PREEMPT Wed Mar 22 10:42:20 CST 2023`.
- Cmdline includes `androidboot.hardware=qcom`,
  `androidboot.usbcontroller=a600000.dwc3`, `buildvariant=user`,
  `lpm_levels.sleep_disabled=1`, `swiotlb=2048`, `loop.max_part=7`.
- Stock config extracted from kernel IKCONFIG (`rom/f22-stock.config`,
  6,267 lines):
  - `CONFIG_MODULES=y`, `CONFIG_MODVERSIONS=y`,
    `CONFIG_MODULE_SIG=y`, **`CONFIG_MODULE_SIG_FORCE=y`**,
    `CONFIG_MODULE_SIG_SHA512=y`, no MODULE_FORCE_LOAD.
  - `CONFIG_OVERLAY_FS=y` (no redirect_dir/index).
  - `CONFIG_CFG80211=y`, **`CONFIG_MAC80211` not set** (stock has no
    mac80211; NetHunter fragment adds `=m` — final .config must prove it).
  - `CONFIG_HID=y`, `CONFIG_USB_GADGET=y`.
  - **`CONFIG_BT_RFCOMM` and `CONFIG_CAN` not set** in stock; fragment
    adds both as `=m` — final .config assert already in script, keep.
  - `CONFIG_LTO_NONE=y`, Shadow Call Stack off — stock already matches
    the script's BUILD-11 parity forcing. Good.
  - `CONFIG_LOCALVERSION="-perf"`, release string `4.14.180-perf+`
    (the `+` is scmversion). Script sets `-perf-BilluHunter`, which
    changes vermagic — see risk R1 below.
  - No KSU/SUSFS in stock config (expected).

### Encryption / recovery-relevant
- `/data`: **ext4**, `inlinecrypt`, `fileencryption=ice`,
  `keydirectory=/metadata/vold/metadata_encryption`, quota,
  reservedsize=128M, checkpoint=block. **No `wrappedkey`, no `:v2`**
  policy string — this is the FBEv1-style config (stock), opposite of
  crDroid FBEv2/f2fs. Same line in vendor fstab, boot ramdisk fstab and
  stock recovery.fstab.
- `/metadata`: ext4, first_stage_mount, formattable.
- Keymaster **4.0** (`android.hardware.keymaster@4.0-service-qti`,
  vintf manifest @4.0), gatekeeper **1.0**. Binaries/libs present in
  vendor and in stock recovery ramdisk (keymaster@4.0 service +
  gatekeeperd). Blob match for our TWRP is still UNVERIFIED — decrypt
  proof needs a test-boot on F.22 data, nothing here proves it.
- Stock recovery ramdisk prop: sdk 30 vendor fingerprint, release 12.

### QCACLD (internal Wi-Fi)
- Stock driver: `/vendor/lib/modules/qca_cld3_wlan.ko`, 15,158,126 B,
  MD5 `9e117e0fa644c01c5dd7477828c20590`,
  SHA-256 `6e08930dca57e6d0e5ebdf793db1306d5dcc1987772710642680281e57edc629`.
- **Version string now extracted: `5.2.022.4J`**
  (`5.2.022.4J +PANIC_ON_BUG; 2023-03-22T02:44:02Z`). This closes the
  earlier "QCACLD version unverified" gap.
- vermagic `4.14.180-perf+ SMP preempt mod_unload modversions aarch64`,
  `depends=` empty, license Dual BSD/GPL, description
  `WLAN HOST DEVICE DRIVER`, paths `qcacld-3.0/...` + `qca-wifi-host-cmn/...`.
- Load path: `vendor/etc/init/hw/init.target.rc` —
  `insmod /vendor/lib/modules/qca_cld3_wlan.ko` sits under the trigger
  `on property:vendor.usb.controller=*`. That property is set in the
  `on boot` block (`setprop vendor.usb.controller a600000.dwc3`).
  So the stock insmod fires from the **boot trigger**, i.e. after
  post-fs-data. It is also listed in `modules.load`, and
  `modules.dep` shows no dependencies.
- Vendor has **32 .ko** total (audio techpack set, wil6210, mpq, tspp,
  rdbg, qca_cld3_wlan). Audio modules load at `early-init` via
  `exec u:r:vendor_modprobe:s0 -- /vendor/bin/modprobe -a -d
  /vendor/lib/modules ...`. No `gspca_main.ko` in stock vendor.
- **Our bundled patched QCACLD is OLDER than stock**: vendor-drivers
  bundle reports host-cmn `5.1.1.17I` / cld3 `5.1.0.22C` vs stock
  `5.2.022.4J`. It proved monitor/injection on crDroid; on F.22 the
  firmware/board-data (odm `etc/wifi/*bdwlan*.b0c`, vendor
  `firmware/wlan/qca_cld/`) pairing with a 5.1-generation driver is
  UNVERIFIED. This is a real compatibility risk, not a formality.
- SELinux: no specific file_contexts entry for
  `/vendor/lib/modules/qca_cld3_wlan.ko`; it falls under the default
  vendor label (`u:object_r:vendor_file:s0` class). Any replacement
  file must carry a label init/vendor_modprobe can read+load; a file
  left as `system_data_file`/`adb_data_file` will be denied.

## 2. Script modification analysis (build-oxygenos.sh, current state)

Current script already has: H.40 commit `180d7876...` pinned (not exact
F.22 source — keep that label honest), donor crDroid 17.0 commit pinned,
oplus.config conditional merge, final .config fail-hard asserts
(KSU/SUSFS/HID/BT_RFCOMM/CAN/USB_GADGET), boot-base safety stop,
OxygenOS ROM assert, English module description. crDroid script untouched.

Stage-by-stage changes still needed before any build proposal:

- **Stage 0 toolchain**: clang 18.1.3/GCC 13.3.0 pinned vs stock
  clang 10.0.7. Compile of the 4.14.180 OnePlusOSS tree with clang 18 is
  UNVERIFIED. Small compile test first (defconfig + one directory),
  error file/line decides; do not swap compiler on andaaz. Fallback
  candidate is a stock-era clang pin, only if the test proves need.
- **Stage 1 source**: H.40 pin stays, labelled not-F.22-exact. The
  vooc 3-line H.33→H.40 difference vs F.22 remains unverified; Warp
  charging test must watch it.
- **Stage 2 KSU/SUSFS**: donor is crDroid 17.0 (4.14.357-era tree)
  copied into 4.14.180. Hook/API drift is the risk. Dry-run the port
  patch, one patch / one compile proof, stop on reject. KSU-Next 3.4.2
  + SUSFS 2.4.0 version asserts already present; keep app-version check.
- **Stage 3/4 patches**: 43 patches. Dry-run all on the OOS tree;
  kcal/sound-control (techpack stub in OnePlusOSS) and sweep2wake are
  the known-risky ones. Smallest correct rebase, never whole-file
  overwrite; skip what OOS already has.
- **Stage 5 config**: base must be OOS `vendor/sm8150-perf_defconfig`
  verified against `rom/f22-stock.config` (diff report), then fragment.
  Fragment is 810 lines / 626 `=m`. Add a fragment-vs-final diff gate:
  every fragment CONFIG that silently drops in olddefconfig is listed
  and either fixed or explicitly accepted. Extend fail-hard asserts:
  MAC80211, OVERLAY_FS, MODULE_SIG state, CFG80211.
- **R1 — vermagic / stock vendor modules (CRITICAL, new)**:
  stock release is `4.14.180-perf+`, script LOCALVERSION
  `-perf-BilluHunter`, MODVERSIONS=y, MODULE_SIG_FORCE=y. The 32 stock
  vendor modules (audio set loads at early-init) will refuse to load on
  our kernel if vermagic/CRC/signature do not match — audio and other
  vendor functions can die even if the kernel boots. Options to decide
  with proof, in order of preference: (a) match release string to stock
  and relax SIG_FORCE in our config, then test stock audio modules
  loading; (b) rebuild the vendor module set from source in-script;
  (c) accept and document broken vendor modules — NOT acceptable for a
  release. This must be settled by a test-boot lsmod/dmesg proof, not
  assumed. Note the crDroid line never faced this because vendor_dlkm
  modules were replaced wholesale.
- **Stage 7 QCACLD**: compile against OOS tree; version gap 5.1 vs
  stock 5.2.022.4J must be recorded in the build report. Symbol/ABI
  check vs stock .ko undefined symbols; `get_task_cred` export fix
  already in script — verify it is still needed/present on OOS tree.
- **Stage 9 sign**: script signs modules with sha256; stock config is
  SIG_SHA512 + SIG_FORCE. Sign with the final config's hash (sha512)
  to match stock expectations, and assert it.
- **Stage 10 firmware**: 417-file crDroid set does not transfer as a
  count. Recount for OOS; stock-collision skip rule stays (customize.sh
  already drops bundled files that exist on device). The service.sh
  firmware mirror bind over `/vendor/firmware` — vendor/firmware is a
  real directory in F.22 EROFS; bind-mount over it is the same proven
  mechanism as crDroid, but SELinux context step (vendor_firmware_file)
  must be re-proven on OOS.
- **Stage 11 packaging — the Option B change**:
  - REMOVE the AnyKernel vendor-mount/copy block entirely. On EROFS it
    can only fail, and today it fails as a WARNING while the kernel
    still flashes — leaving stock wlan against a mismatched kernel.
    Silent partial success is the worst outcome; either abort or do
    not attempt it. Recommendation: kernel zip flashes kernel only.
  - Move `qca_cld3_wlan.ko` into the **module zip** at
    `system/vendor/lib/modules/qca_cld3_wlan.ko` (KSU/Magisk overlay
    path for /vendor), remove the "vendor driver duplicate in module
    zip" assert and the AK3 `vdlkm/` staging; update packaging asserts
    to match the new layout. `gspca_main.ko` has no stock vendor copy,
    so it can ship as a normal manual module.
  - Zip labels/asserts stay OxygenOS 12.1 F.22 only; ROM assert keep,
    and strengthen: check fingerprint contains F.22-era build or
    `ro.build.version.release=12` + device, abort otherwise.
- **Stage 12 verify**: name-by-name diff twice, counts recounted for
  OOS (774/417 are crDroid numbers), full log read, hash list. GitHub
  green alone is not proof.

## 3. Option B timing / SELinux (module-zip overlay for QCACLD)

Question: will the patched driver be in place at
`/vendor/lib/modules/qca_cld3_wlan.ko` before init insmods it, with a
label init can load?

Timing chain (pakka parts):
1. First-stage init mounts vendor (EROFS, ro) from fstab.
2. `early-init`: audio modprobe (not wlan).
3. post-fs-data: KernelSU ksud runs module stage; overlay/metamodule
   mounts and `post-fs-data.sh` scripts run here (blocking, before
   zygote/boot trigger completes). Magisk magic-mount is also
   post-fs-data.
4. `on boot` block sets `vendor.usb.controller`, which queues the
   property trigger that insmods qca_cld3_wlan.ko.

So on paper the overlay/bind at post-fs-data lands **before** the wlan
insmod trigger. That makes Option B timing-feasible — better than the
other Muse's initial worry — but three things remain UNVERIFIED and
each can silently leave the stock driver loaded:
- **Metamodule dependency**: current KernelSU-Next needs a metamodule
  (meta-overlayfs) for system/vendor overlay; its supported partitions
  include vendor, but whether the exact metamodule on Sir's phone
  mounts `system/vendor/...` onto the EROFS /vendor, and at which
  stage, is unproven on OxygenOS. If the metamodule is absent/disabled,
  Option B does nothing.
- **Safer B-variant**: do not rely on overlay alone. Ship our own
  `post-fs-data.sh` in the module that bind-mounts the single file
  over `/vendor/lib/modules/qca_cld3_wlan.ko`, makes it private, sets
  context, and logs hash-before/after. Single-file bind over EROFS is
  the same mechanism already proven for the firmware mirror. This
  removes metamodule timing from the critical path; rollback = disable
  module.
- **SELinux label**: bind-mounted file keeps the source file's label.
  Source in /data/adb/modules will be `system_data_file`-class unless
  relabelled. Must `chcon u:object_r:vendor_file:s0` (verify exact
  stock label on device with `ls -Z` before first test) and confirm no
  avc denial for init insmod in dmesg/logcat. Also add a sepolicy.rule
  only if a denial is actually observed — no blanket permissive.
- **Proof per boot** (mandatory in service.sh/boot-completed check):
  loaded module hash/version (`/sys/module/wlan/version` or dmesg
  version line), wlan0 present, monitor mode + scan, twice. If stock
  5.2.022.4J loaded instead, log FAIL loudly — never silent.
- **Module signing**: patched .ko must be signed with our kernel's key
  and vermagic must match our kernel release exactly, or insmod fails
  under SIG_FORCE/MODVERSIONS and Wi-Fi is dead. Same gate as R1.

Fallback remains Option A (built-in QCACLD) if B's timing/label proof
fails on device; D (rebuild vendor image) and E (new logical partition)
stay rejected: AVB/OTA breakage and super-layout risk.

## 4. Unverified / risks (do not claim as done)
1. Clang 18.1.3 compiling the OOS 4.14.180 tree.
2. 43-patch dry-run on OOS tree (kcal/sound/sweep2wake highest risk).
3. KSU-Next 3.4.2 + SUSFS 2.4.0 legacy integration on 4.14.180.
4. R1: stock vendor modules (audio etc.) loading on our kernel —
   vermagic/SIG_FORCE/CRC. Potential silent feature loss.
5. QCACLD 5.1-generation patched driver vs F.22 5.2 firmware/board
   data: monitor/injection and even basic wlan0 unproven on F.22.
6. Option B on-device: metamodule vendor overlay, bind-mount timing,
   SELinux label, per-boot proof.
7. Recovery decrypt on stock FBEv1/ext4 with keymaster 4.0/gatekeeper
   1.0 blobs — test-boot proof only.
8. H.40 source vs exact F.22 source differences (incl. vooc lines).
9. Module/firmware recount for OOS; load order; app-button function.
10. Warp charging on F.22 (charger already suspect; H.40 vooc delta).

## 5. Recommended order (Sir decides each step)
1. Recovery decrypt test-boot proposal (FBEv1/ext4, blobs from F.22).
2. Small toolchain compile test on OOS tree.
3. Patch dry-run 43/43 + KSU/SUSFS dry-run.
4. Script packaging change to Option B (kernel zip kernel-only;
   module zip carries QCACLD + post-fs-data bind + proof logging),
   R1 decision with vermagic plan.
5. QCACLD compile + symbol check.
6. Only then build proposal to Sir; test-boot, function tests twice,
   permanent flash is Sir's hand and Sir's decision.
