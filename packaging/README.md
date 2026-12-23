# Packaging a flashable zip

LineageOS 23.2 / Android 16. The release zip is a **raw boot image write**, not an AnyKernel3 repack. It
contains:

```
99pitykernel.sh                  memory/schedutil/v1.3 tuning + Kitsune cleanup (service.d)
boot.img                         complete image, header and clean ramdisk from template
PityKernelManager.apk            companion app (1.2.0)
KernelSU-Next-manager.apk        KernelSU-Next manager UAPI 6 (v3.4.2-405, signature 79e590…)
ksud                             KernelSU-Next ksud UAPI 6 (installed to /data/adb/ksud)
META-INF/com/google/android/update-binary
META-INF/com/google/android/updater-script
```

## Clean ramdisk (no Kitsune/Magisk)

Any raw boot repack inherits the template's ramdisk. If `TEMPLATE` is a
Kitsune/Magisk-patched boot image, its `magiskinit`, `.backup/` and `overlay.d/`
would be carried into the new image and conflict with KernelSU-Next.
`mkboot.sh` now detects that automatically: it restores `.backup/init` as
`/init`, drops `.backup/` and `overlay.d/` (including `.backup/.rmlist` entries),
and refuses to finish if any `magisk`/`kitsune` marker remains in the new
ramdisk. A clean LineageOS `boot.img` (for example the device's stock boot
backup) can be used directly as `TEMPLATE`.

## The `os_version` trap

AnyKernel3 calls `mkbootimg` without `--os_version/--os_patch_level`, so the
resulting image advertises `os_version=0`. The Qualcomm bootloader forwards that
value to the Keymaster TA; with `0` the TA rejects the key blob under
`/metadata/vold/metadata_encryption/key/` (`KM_ERROR_INVALID_KEY_BLOB`) and vold
fails with `init_user0_failed`, i.e. `/data` cannot be decrypted.

`mkboot.sh` therefore reads every header field from a **known-good boot image**
and only replaces kernel, ramdisk and DTB. The header is verified field by field
after packing.

## Build

You need a working `boot.img` from the same ROM (`TEMPLATE`) and AOSP
`mkbootimg.py` (`MKBOOTIMG`).

```bash
# 1. build the kernel (Image.gz + dtbs), see the main README
# 2. build the app
cd manager && ANDROID_HOME="$HOME/Android/Sdk" ./build.sh && cd ..
cp manager/build/PityKernelManager.apk packaging/
cp /path/to/KernelSU-Next-manager.apk packaging/   # v3.4.2-405 UAPI 6
cp /path/to/ksud packaging/ksud                    # ksud UAPI 6

# 3. create the zip
cd packaging
TEMPLATE=/path/to/stock_boot.img \
MKBOOTIMG=/path/to/mkbootimg.py \
./mkzip-pity.sh
```

`mkzip-pity.sh` calls `mkboot.sh` with `OUT_DIR` pointing at its work directory
and writes `boot.img` directly, so no intermediate `boot_pity.img` is left
inside the zip. Set `ZIP=` to choose the output path and `KSU_KSUS=` if `ksud`
is not at `packaging/ksud`. The bundled manager/ksud are the UAPI 6 pair
(v3.4.2-405); keep them matched to the kernel's `KERNEL_SU_UAPI_VERSION 6`.

## Flashing

`update-binary`:

1. detects the active slot (`ro.boot.slot_suffix`),
2. backs up the current `boot` partition to
   `/sdcard/boot_backup-pity-<timestamp>.img`,
3. extracts and writes `boot.img` with `dd ... conv=fsync` and verifies sha256,
4. cleans residual `/data/adb/magisk*` / `.magisk` / `stub.apk` without touching
   `/data/adb/ksu`, `/data/adb/modules` or `/data/adb/pitymanager`,
5. installs `ksud` UAPI 6 to `/data/adb/ksud`,
6. installs `99pitykernel.sh` into `/data/adb/service.d` when available,
7. copies `PityKernelManager.apk` and `KernelSU-Next-manager.apk` to `/sdcard`
   and `/data/local/tmp` and writes a one-shot `service.d` script that installs
   both on the next boot.

It never touches `dtbo`, `super`, `data` or `metadata`. On boot,
`99pitykernel.sh` removes residual Kitsune/Magisk files under `/data/adb`
(`magisk`, `magisk.db*`, `.magisk`, `magisk32/64`, `magiskinit`, `stub.apk`)
while preserving `/data/adb/ksu`, `/data/adb/modules`,
`/data/adb/pitymanager`, `/data/adb/service.d` and `/data/adb/post-fs-data.d`.

> `update-binary` reports the `os_version` embedded in `boot.img` and warns if it
> is zero. Always build the zip with a **`TEMPLATE` from your own LineageOS 23.2
> (Android 16) ROM** so the header, patch level and clean ramdisk match your
> firmware.
