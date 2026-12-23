# PityKernel

Custom **Linux 4.14.357-openela** kernel for the **LG V50 ThinQ (`flashlmdd`)**
running **LineageOS 23.2**, plus **PityKernel Manager**, a small companion app to
tune it from the device.

Built on top of [LineageOS/android_kernel_lge_sm8150](https://github.com/LineageOS/android_kernel_lge_sm8150)
(branch `lineage-23.2`) with memory, display, GPU and security changes aimed at
daily use on the Snapdragon 855.

```
uname -r  ->  4.14.357-openela-PityKernel+
```

| | |
|---|---|
| **Device** | LG V50 ThinQ — `flashlmdd` (SM8150 / Snapdragon 855) |
| **ROM** | LineageOS 23.2 (Android 16) |
| **Kernel** | 4.14.357 + OpenELA patches |
| **Base** | LineageOS `android_kernel_lge_sm8150`, branch `lineage-23.2`, commit `d4f335e` |
| **App** | `com.pitykernel.manager` (GPL-3.0) |

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/1.jpg" width="24%" alt="PityKernel Manager — screenshot 1">
  <img src="docs/screenshots/2.jpg" width="24%" alt="PityKernel Manager — screenshot 2">
  <img src="docs/screenshots/3.jpg" width="24%" alt="PityKernel Manager — screenshot 3">
  <img src="docs/screenshots/4.jpg" width="24%" alt="PityKernel Manager — screenshot 4">
</p>

---

## Download

Grab the flashable zip from the [**Releases**](../../releases) page:

- `PityKernel-4.14.357-openela-PityKernel+-flashlmdd-v1.3.zip` — raw `boot.img` (ramdisk stock limpio) + tuning script + both APKs
- `PityKernelManager.apk` — the companion app (1.2.0)
- `KernelSU-Next-manager.apk` — KernelSU-Next manager (v3.4.2-405, UAPI 6) required for root
- `SHA256SUMS.txt` — checksums

The zip is meant for the **LineageOS recovery**. It writes the **active `boot` slot**
and backs up the current one to `/sdcard/boot_backup-pity-<timestamp>.img` before
touching anything. It does **not** modify `dtbo`, `super`, `data` or `metadata`.

### Flash

Only tested on **LineageOS 23.2**. Flash from the **LineageOS recovery** included
with the ROM, either via **ADB sideload** or from the **sdcard/internal storage**
in the recovery.

1. Reboot to **LineageOS recovery**.
2. Flash the zip:
   - **ADB sideload**: choose **Apply update → Apply from ADB**, then run:

     ```bash
     adb sideload PityKernel-4.14.357-openela-PityKernel+-flashlmdd-v1.3.zip
     ```

   - **From sdcard**: choose **Apply update → Apply from internal storage/sdcard**
     and select the zip.
3. Reboot to system.
4. Verify:

```bash
adb shell 'uname -r'          # 4.14.357-openela-PityKernel+
adb shell 'ls /sys/class/kcal'
```

The zip also copies `KernelSU-Next-manager.apk` (v3.4.2-405, UAPI 6) and
`PityKernelManager.apk` (1.2.0) to `/sdcard` and `/data/local/tmp`, installs
both on the first boot, and installs the matching `ksud` UAPI 6 into
`/data/adb/ksud`. This kernel uses KernelSU-Next UAPI 6: **do not update the
manager/ksud to UAPI 7** or modules/Zygisk will stop starting. Open
**KernelSU-Next** and grant root; `su` becomes available after that.

> **Kitsune Mask / Magisk conflict:** the `boot.img` in this zip has a clean
> LineageOS ramdisk (`/init -> /system/bin/init`, no `.backup/` or `overlay.d/`).
> Do not reuse a Kitsune/Magisk-patched `boot.img` as template. If Kitsune is
> still in `/data/adb`, remove only its leftovers (`/data/adb/magisk`,
> `/data/adb/magisk.db`, `/data/adb/.magisk`, ...) without touching
> `/data/adb/ksu`, `/data/adb/modules` or `/data/adb/pitymanager`;
> `99pitykernel.sh` also performs this cleanup on boot. See
> [`docs/KITSUNE_MIGRATION.md`](docs/KITSUNE_MIGRATION.md) for the full cleanup,
> flashing and verification steps.

To roll back, restore the backup boot image written by the installer
(`/sdcard/boot_backup-pity-<timestamp>.img`) to the `boot` partition, or restore
the stock boot image of your ROM using fastboot or your usual method.

---

## What's new in v1.3

- **LineageOS 23.2 / Android 16 port**: rebased on `lineage-23.2` for
  `flashlmdd`, with the refreshed SM8150 drivers, DTS and
  `4.14.357-openela` (was `4.14.355-openela`).
- **Android 16 boot packaging**: `mkboot.sh` preserves the ROM's own header
  (`os_version` / patch level) from the stock template, and `update-binary`
  no longer requires the Android 15 `os_version` (`a601001e`); it only warns
  when the value is zero. The zip also bundles a `SHA256SUMS` manifest and
  verifies `boot.img` before flashing.
- **Manager 1.2.0**: about screen updated for `4.14.357-openela` (same app
  version and feature set as v1.2).

Included from v1.2:

- **Simple LMK**: reclaim threshold `pressure >= 95` (instead of only `100`),
  `needs_reclaim` cleared before `scan_and_kill()`, `MINFREE=384` MiB and a
  race-free 5 s delayed-work fallback that requests reclaim when
  `si_mem_available() < 100` MiB or a request is still pending.
- **VM / zram single source**: `vm.swappiness=100`,
  `vm.watermark_scale_factor=100` (Manager slider max 150),
  `vm.page-cluster=2`. Old `/data/adb/pitymanager/preset.sh` values are
  migrated/clamped at boot by `99pitymanager.sh`.
- **Docs / diagnostics**: PSI is disabled (`# CONFIG_PSI is not set`), so the
  Manager no longer probes `/proc/pressure/memory`. Vendor HAL issues
  (Bluetooth VINTF, fingerprint `Session::Session`, camera provider 2.4) and
  pstore/ramoops DT reservation are tracked separately in
  [`docs/VENDOR_HAL_DIAGNOSTICS.md`](docs/VENDOR_HAL_DIAGNOSTICS.md).
- **Clean ramdisk**: `mkboot.sh` strips Kitsune/Magisk from the template
  ramdisk (restores `.backup/init`, removes `.backup/` + `overlay.d/`) and
  fails the build if any Magisk/Kitsune marker remains.
- **Packaging fixes**: no stray `boot_pity.img` inside the zip, both APKs
  bundled; `99pitykernel.sh` removes residual Magisk/Kitsune files under
  `/data/adb` without touching KernelSU, modules or the Manager data.

For reference, PityKernel v1.1 introduced:

| Feature | Control | Default |
|---|---|---|
| **KernelSU-Next** (manual hooks, 4.14 non-GKI) | KernelSU-Next app | active |
| **Simple LMK** | `/sys/module/lowmemorykiller/parameters/minfree` | active |
| **CASS** (Capacity Aware Superset Scheduler) | automatic | active |
| **Tri-cluster API + cpumasks** | `/sys/kernel/tricluster/{little,big,prime,affinity}` | read-only |
| **devfreq GPU boost** | `/sys/module/devfreq_boost/parameters/{boost_freq,boost_ms}` | 499 MHz / 80 ms |
| **CAF CPU boost** | `/sys/module/cpu_boost/parameters/input_boost_ms` | off until configured |
| **Adrenoboost** | `/sys/module/governor_msm_adreno_tz/parameters/adrenoboost` | 0 |
| **Wakelock Blocker v1.1.0** | `/sys/class/misc/boeffla_wakelock_blocker/` | empty (blocks nothing) |
| **Dynamic Fsync** | `/sys/kernel/dyn_fsync/dyn_fsync_active` | 0 (off) |

Notes:

- **KernelSU-Next** uses manual hooks on 4.14 non-GKI (`fs/exec.c`, `fs/open.c`,
  `fs/stat.c`, `fs/read_write.c`, `drivers/input/input.c`, `kernel/reboot.c`,
  `kernel/sys.c`). Use the bundled manager (v3.4.2-405, UAPI 6, signature
  `79e590…`) with the bundled `ksud` UAPI 6; `su` starts responding after that.
  Do not switch to a UAPI 7 manager/ksud.
- **Simple LMK** replaces the old lowmemorykiller, so the defconfig disables
  `ANDROID_LOW_MEMORY_KILLER`, `MEMCG` and `PSI`.
- **Dynamic Fsync** starts at `0`, so `fsync()` keeps blocking and a power loss
  should not corrupt `/data`. Enable it from the Manager if write speed matters.

---

## Features

### Display — KCAL

A new SDE driver (`drivers/gpu/drm/msm/sde/sde_kcal.c`) programs the DSPP PCC
block with an S3.15 3×3 matrix (RGB gains + BT.601 saturation + contrast/value).
Two interfaces are exposed:

```
/sys/class/kcal/                     native, extended range
  red green blue   0..2047   (256 = neutral)
  sat              0..511    (255 = neutral)   alias: saturation
  val              0..511    (255 = neutral)   alias: value
  con              0..511    (255 = neutral)   alias: contrast

/sys/devices/platform/kcal_ctrl.0/   classic layout probed by FKM / Kernel Adiutor
  kcal  kcal_sat  kcal_val  kcal_cont  kcal_min  kcal_enable
```

```bash
echo 300 > /sys/class/kcal/red        # warmer
echo 220 > /sys/class/kcal/sat        # less saturated
echo 256 > /sys/class/kcal/red
echo 255 > /sys/class/kcal/sat        # reset
```

The matrix is only written when at least one value differs from neutral, so the
hardware stays untouched by default.

### GPU — Adreno 640

- **v2 boards** (`sm8150-v2.dtsi`): `gpu-pwrlevels-0` level 0 goes from 585 to
  **675 MHz**. The OPP already existed in `gpu_opp_table_v2`; the number of levels
  is kept at 6 so the GMU/AOP indices stay aligned.
- **v1 boards** (`sm8150-gpu.dtsi`): adds the `opp-675000000 @ TURBO_L1` entry and
  moves level 0 from 600 to 675 MHz.
- **CA jump**: `qcom,enable-ca-jump`, `qcom,ca-target-pwrlevel = <1>`,
  `qcom,ca-busy-penalty = <12000>` — with a busy render context the GPU jumps
  straight to the high level instead of ramping up one step at a time.

750 MHz does not exist on SM8150: KGSL sends an index to the GMU, the GMU votes
`gfx.lvl` over RPMh, and the GPU PLL is owned by the AOP. 675 MHz is the
documented ceiling of the Adreno 640 and the value already present in this tree.

### Memory — zram

- `CONFIG_CRYPTO_LZ4HC=y` and `CONFIG_CRYPTO_ZSTD=y`, so `lz4hc` and `zstd` are
  available to zram (`lz4` stays the kernel default).
- PSI disabled (`# CONFIG_PSI is not set`), `zram` writeback disabled.
- Tuning script sets `vm.swappiness=100`, `vm.watermark_scale_factor=100`,
  `vm.page-cluster=2` and extends `schedutil` `down_rate_limit_us` to 30 ms
  (the fast ramp-up set by perfd is left alone).

### Config / hardening

Debug and profiling overhead removed for production use:

```
DEBUG_INFO  PAGE_OWNER  SCHEDSTATS  IOMMU_DEBUG*  IOMMU_TESTS  LKDTM  IPC_LOGGING
```

while keeping `SLAB_FREELIST_HARDENED/RANDOM`, `FORTIFY_SOURCE`,
`HARDENED_USERCOPY`, `ARM64_SW_TTBR0_PAN`, `RANDOMIZE_BASE`, `MODULE_SIG_FORCE`,
`STATIC_USERMODEHELPER`, `PANIC_ON_OOPS` and adding `BUG_ON_DATA_CORRUPTION`.
`CONFIG_DEBUG_FS` is kept.

### PityKernel Manager

The app bundled in the zip (`manager/` in this repo, v1.2.0) exposes KCAL,
schedutil per-cluster limits, Adreno governor and frequency limits, zram
algorithm/swap, thermal zones and three presets (*Battery saver*, *Daily smooth*,
*Game 675 MHz*). The **System → PityKernel · extras** tab adds Adrenoboost, CPU
and devfreq boost, Wakelock Blocker, Dynamic Fsync and tri-cluster info.
It only enables writes when `uname -r` contains `PityKernel`, and needs root
(KernelSU-Next or Magisk) for changes.

---

## Build from source

### Requirements

- AArch64 cross toolchain and **Clang** (the tree is built with Clang + LLD + LLVM IAS)
- `dtc` with **device-tree overlay/plugin** support (the in-tree `dtc` lacks it)
- Python 3, `zip`, standard kernel build dependencies
- ~10 GB free space

### Kernel

```bash
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export CC=clang
export CLANG_TRIPLE=aarch64-linux-gnu-
export LLVM_IAS=1

make O=out ARCH=arm64 vendor/lineageos_flash_defconfig

make -j"$(nproc)" O=out ARCH=arm64 \
  CC=clang LLVM_IAS=1 CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu- \
  AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip LD=ld.lld \
  Image.gz

# LGE overlays need an external dtc with plugin support
make -j"$(nproc)" O=out ARCH=arm64 \
  CC=clang LLVM_IAS=1 CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu- \
  AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip LD=ld.lld \
  DTC=/usr/bin/dtc dtbs
```

Outputs: `out/arch/arm64/boot/Image.gz`, `out/arch/arm64/boot/dts/qcom/*.dtb`.

> **Note on newer Clang:** Clang 21+ turns some legacy warnings into errors. The
> tree already carries the small environment patches used for the release build:
> `scripts/mkcompile_h`, `scripts/sign-file.c`, `scripts/extract-cert.c`,
> `Makefile` (`-Wno-default-const-init-var-unsafe`), plus `CFLAGS_*.o` in
> `techpack/audio/asoc/codecs/Kbuild` and `drivers/staging/qcacld-3.0/Kbuild`.

### Packing a flashable zip

`packaging/` contains the on-device installer and tuning script used by the
release. See [`packaging/README.md`](packaging/README.md) for the zip layout and
the important `os_version` / `os_patch_level` detail (getting it wrong breaks
`/data` decryption with `init_user0_failed`).

### App

See [`manager/README.md`](manager/README.md). It builds with the Android SDK only:

```bash
cd manager
ANDROID_HOME="$HOME/Android/Sdk" ./build.sh
```

---

## Repository layout

```
arch/ drivers/ fs/ kernel/ mm/ net/ ...   kernel source (GPL-2.0)
manager/                                  PityKernel Manager app (GPL-3.0)
packaging/                                zip installer, tuning and build scripts
docs/                                     technical notes
README.md
COPYING                                   GPL-2.0 (kernel)
```

## Known limits

- **`MODULE_SIG_FORCE=y`**: `.ko` files signed with another key will not load. On
  `flashlmdd` touch, panel, Wi-Fi and most drivers are built-in, so no functional
  loss is expected.
- GPU overclocking beyond 675 MHz is not possible from the kernel (AOP owns the PLL).
- **Vendor HALs and pstore/ramoops** (Bluetooth VINTF `IBluetoothHci/default`,
  fingerprint `Session::Session`, `camera.provider@2.4`, DT reserved-memory
  ramoops) are vendor/ROM integration issues, **not kernel bugs**. See
  [`docs/VENDOR_HAL_DIAGNOSTICS.md`](docs/VENDOR_HAL_DIAGNOSTICS.md).

## Credits

- [LineageOS](https://github.com/LineageOS) — `android_kernel_lge_sm8150` base
- [OpenELA](https://www.openela.org/) — 4.14 stable patches
- LG / Qualcomm — original SM8150 sources and firmware interfaces
- KCAL interface layout compatible with franciscofranco's KCAL and FKM probes

## License

- Kernel: **GPL-2.0** — see [`COPYING`](COPYING).
- PityKernel Manager: **GPL-3.0** — see [`manager/LICENSE`](manager/LICENSE).

This project is not affiliated with LG, Qualcomm or LineageOS. Flashing custom
software is at your own risk.
