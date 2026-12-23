# BilluHunter OxygenOS 12.1 F.22 - separate script line

Status: SCRIPT PREPARED ONLY. Build NOT run (Sir order 2026-12-24).

Base: crDroid Android 16 script structure (1703 lines) copied, crDroid boot-base removed.
Changed: source OnePlusOSS/android_kernel_oneplus_sm8150, branch oneplus/sm8150_s_12.1_op7pro (kernel 4.14.180, sm8150-perf_defconfig), separate work dir ~/nethunter-oxygenos-build, safety stop until exact F.22 commit pinned.

Before any build (Sir approval required each step):
1. Pin exact F.22 commit (OOS_KERNEL_COMMIT).
2. Supply OOS F.22 stock boot-base.img.
3. Dry-run all patches on OOS tree; rebase failures, stop on fail.
4. Toolchain compile test (clang 18.1.3/gcc 13.3.0 may not compile old tree).
5. QCACLD version/vendor_dlkm check on OOS; monitor/injection proof separate.
6. Module/firmware counts recount (774/417 are crDroid numbers, not OOS).
7. Zip ROM assert: OxygenOS 12.1 F.22 only, never mix with crDroid zip.
8. Recovery decrypt test-boot first (stock FBEv1/ext4; crDroid is FBEv2/f2fs).

Order: recovery decrypt proof -> kernel compile/test-boot -> QCACLD.
