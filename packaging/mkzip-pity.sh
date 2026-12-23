#!/usr/bin/env bash
# mkzip-pity.sh - package PityKernel as a flashable zip (raw boot.img).
#
# Unlike AnyKernel3, this does not repack the boot image: it is built with
# mkboot.sh from a known-good template, so os_version/os_patch_level stay intact
# and init_user0 does not break.
#
# Usage:
#   TEMPLATE=/path/to/stock_boot.img ./mkzip-pity.sh
#   PityKernelManager.apk and KernelSU-Next-manager.apk may be placed next to
#   this script to bundle the apps.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KERNEL_DIR="${KERNEL_DIR:-$(cd "$HERE/.." && pwd)}"
KVER="$(cat "$KERNEL_DIR/out/include/config/kernel.release" 2>/dev/null || echo unknown)"
ZIP="${ZIP:-$PWD/PityKernel-${KVER}-flashlmdd-v1.3.zip}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "== kernel release: ${KVER}"
[ -f "$KERNEL_DIR/out/arch/arm64/boot/Image.gz" ] \
	|| { echo "!! Image.gz missing, build the kernel first"; exit 1; }

# Write boot.img directly into the staging tree so no intermediate
# boot_pity.img is left inside the final zip.
OUT_DIR="$WORK" "$HERE/mkboot.sh" --out boot.img

mkdir -p "$WORK/META-INF/com/google/android"
[ -f "$HERE/99pitykernel.sh" ] && cp "$HERE/99pitykernel.sh" "$WORK/99pitykernel.sh"

cat > "$WORK/META-INF/com/google/android/updater-script" <<'EOF'
#FLASHAFTERUPDATEV2
#
# Dummy file; update-binary is a shell script (DO NOT CHANGE)
#
EOF

cp "$HERE/update-binary" "$WORK/META-INF/com/google/android/update-binary"

# Bundle the companion apps when they are available next to this script.
# update-binary copies them to /sdcard and installs them on first boot.
if [ -f "$HERE/PityKernelManager.apk" ]; then
	cp "$HERE/PityKernelManager.apk" "$WORK/PityKernelManager.apk"
	echo "== app bundled: PityKernelManager.apk"
fi
if [ -f "$HERE/KernelSU-Next-manager.apk" ]; then
	cp "$HERE/KernelSU-Next-manager.apk" "$WORK/KernelSU-Next-manager.apk"
	echo "== app bundled: KernelSU-Next-manager.apk"
fi
# ksud UAPI 6 matching the kernel (KernelSU-Next manager v3.4.2-405).
KSU_KSUS="${KSU_KSUS:-$HERE/ksud}"
if [ -f "$KSU_KSUS" ]; then
	cp "$KSU_KSUS" "$WORK/ksud"
	chmod 755 "$WORK/ksud"
	echo "== ksud bundled: $KSU_KSUS"
else
	echo "!! WARNING: ksud UAPI 6 not found (set KSU_KSUS or place it at $HERE/ksud)"
fi

# SHA-256 manifest of the staged flashable payload (verified by update-binary).
( cd "$WORK" && : > SHA256SUMS
  for f in boot.img ksud 99pitykernel.sh PityKernelManager.apk \
           KernelSU-Next-manager.apk META-INF/com/google/android/update-binary; do
    [ -f "$f" ] && sha256sum "$f" >> SHA256SUMS
  done )

rm -f "$ZIP"
( cd "$WORK" && zip -r9q "$ZIP" . )
echo "== ready: $ZIP"
ls -l "$ZIP"
