# Packaging a flashable zip

The release zip is a **raw boot image write**, not an AnyKernel3 repack. It
contains:

```
99pitykernel.sh                  memory/schedutil/v1.1 tuning (Magisk service.d)
boot.img                         complete image, header copied from a working boot
PityKernelManager.apk            companion app (1.1.0)
KernelSU-Next-manager.apk        KernelSU-Next manager (v3.4.2, expected signature)
META-INF/com/google/android/update-binary
META-INF/com/google/android/updater-script
```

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
cp /path/to/KernelSU-Next-manager.apk packaging/   # optional, bundled as-is

# 3. create the zip
cd packaging
TEMPLATE=/path/to/stock_boot.img \
MKBOOTIMG=/path/to/mkbootimg.py \
./mkzip-pity.sh
```

`mkzip-pity.sh` calls `mkboot.sh` with `OUT_DIR` pointing at its work directory,
so the intermediate `boot_pity.img` is not left behind. Set `ZIP=` to choose the
output path.

## Flashing

`update-binary`:

1. detects the active slot (`ro.boot.slot_suffix`),
2. backs up the current `boot` partition to
   `/sdcard/boot_backup-pity-<timestamp>.img`,
3. extracts and writes `boot.img` with `dd ... conv=fsync`,
4. installs `99pitykernel.sh` into `/data/adb/service.d` when available,
5. copies `PityKernelManager.apk` and `KernelSU-Next-manager.apk` to `/sdcard` and
   writes a one-shot `service.d` script that installs both on the next boot.

It never touches `dtbo`, `super`, `data` or `metadata`.

> `update-binary` warns when the image's `os_version` is not `15.0.0/2026-06`
> (`a601001e`), the value of the ROM this release was built against. If your ROM
> uses a different patch level, build the zip with **your own** `TEMPLATE` so the
> header matches your firmware.
