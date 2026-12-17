# PityKernel Manager

Companion Android app for **PityKernel** on the LG V50 (`flashlmdd`).

The app only enables its controls when `uname -r` contains `PityKernel`, so it is safe
to install on any device but will not touch stock kernels.

## Screenshots

<p align="center">
  <img src="../docs/screenshots/1.jpg" width="24%" alt="PityKernel Manager — screenshot 1">
  <img src="../docs/screenshots/2.jpg" width="24%" alt="PityKernel Manager — screenshot 2">
  <img src="../docs/screenshots/3.jpg" width="24%" alt="PityKernel Manager — screenshot 3">
  <img src="../docs/screenshots/4.jpg" width="24%" alt="PityKernel Manager — screenshot 4">
</p>

## Features

- **KCAL** — live display calibration through `/sys/class/kcal/`
  (RGB 0–2047, saturation/value/contrast 0–511, 256/255 = neutral).
  Also exposes the classic `/sys/devices/platform/kcal_ctrl.0/` layout used by
  Kernel Adiutor and FKM.
- **CPU (schedutil)** — governor and per-cluster min/max frequencies
  (A55, A76 ×3, Prime).
- **GPU (Adreno 640)** — governor and min/max from the 675/499/427/345/257 MHz table.
- **ZRAM** — compression algorithm (`lzo`, `lz4`, `lz4hc`, `zstd`), swap restart,
  `vm.swappiness` (100) and `vm.watermark_scale_factor` (default 100, slider
  max 150). Presets use `vm.page-cluster=2`; old `preset.sh` values are
  migrated/clamped at boot.
- **Thermals** — per-zone readings (`cpu-*-usr`, `gpuss-0-usr`, PMIC, battery).
- **Presets** — *Battery saver*, *Daily smooth* and *Game 675 MHz*, optionally
  re-applied 25 s after every boot.
- **PityKernel extras** (`System → PityKernel · extras`) — Adrenoboost,
  CAF CPU boost, devfreq GPU boost, Wakelock Blocker, Dynamic Fsync and
  tri-cluster info.

Root is required for writes (KernelSU-Next). Read-only views work without root.
PityKernel v1.2 / Manager 1.2.0 has PSI disabled in the kernel, so the status
screen no longer checks `/proc/pressure/memory`.

## Build

The project is plain Java + XML resources; Gradle is not required. You need the
Android SDK with `build-tools;34.0.0` and `platforms;android-34`.

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
./build.sh
# -> build/PityKernelManager.apk
```

`build.sh` generates a local development keystore on first run under
`keystore/` (git-ignored). For a real release, point `PITYKEYSTORE`,
`PITYKEYSTORE_PASS` and `PITYKEYSTORE_ALIAS` at your own key.

## Install

```bash
adb install -r build/PityKernelManager.apk
# or copy the APK to the device and open it
```

The flashable kernel zip also bundles the APK and can install it automatically
through `/data/adb/service.d` (see the main README).

## Layout

```
app/src/main/AndroidManifest.xml
app/src/main/java/com/pitykernel/manager/
  MainActivity.java   UI and feature screens
  Kernel.java         sysfs helpers and kernel detection
  Shell.java          su/sh command runner
  Presets.java        built-in tuning presets
  Ui.java             small view helpers
app/src/main/res/     icons, colors, strings, theme
build.sh              SDK-only build + sign script
```

## License

GPL-3.0. See [LICENSE](LICENSE).
