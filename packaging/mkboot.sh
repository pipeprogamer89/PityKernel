#!/usr/bin/env bash
# mkboot.sh - build a raw boot.img for the LG V50 (flashlmdd) while preserving
# every header field of a known-good boot image, especially
# os_version / os_patch_level.
#
# Why: AnyKernel3 calls mkbootimg WITHOUT --os_version/--os_patch_level
# (tools/ak3-core.sh:381), leaving os_version=0. The Qualcomm bootloader passes
# that value to the Keymaster TA; with 0 the TA rejects the blob under
# /metadata/vold/metadata_encryption/key/ (KM_ERROR_INVALID_KEY_BLOB) and vold
# fails with init_user0_failed.
#
# Usage:
#   TEMPLATE=/path/to/stock_boot.img ./mkboot.sh
#   TEMPLATE=/path/to/stock_boot.img ./mkboot.sh --stock-kernel
#   TEMPLATE=/path/to/stock_boot.img ./mkboot.sh --dtb-file dtb.exp --out boot_exp.img
#
# Environment:
#   KERNEL_DIR   kernel tree (default: repo root)
#   TEMPLATE     *required* known-good boot.img used as header source
#   OUT_DIR      output directory (default: ./out)
#   MKBOOTIMG    path to AOSP mkbootimg.py (default: mkbootimg.py in PATH)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KERNEL_DIR="${KERNEL_DIR:-$(cd "$HERE/.." && pwd)}"
TEMPLATE="${TEMPLATE:-}"
OUT_DIR="${OUT_DIR:-$HERE/out}"
MKBOOTIMG="${MKBOOTIMG:-mkbootimg.py}"

STOCK_KERNEL=0
DTB_FILE=""
OUTNAME=""
while [ $# -gt 0 ]; do
	case "$1" in
		--stock-kernel) STOCK_KERNEL=1; shift;;
		--dtb-file)     DTB_FILE="$2"; shift 2;;
		--out)          OUTNAME="$2"; shift 2;;
		*) echo "!! unknown argument: $1"; exit 1;;
	esac
done

[ -f "$TEMPLATE" ] || { echo "!! TEMPLATE is required and must exist (a working boot.img)"; exit 1; }
mkdir -p "$OUT_DIR"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# ---- 1. read the header of the template (everything but kernel/ramdisk/dtb) --
read -r PAGE KADDR RADDR TAGS OSVER CMDLINE < <(python3 - "$TEMPLATE" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
ps = struct.unpack('<I', d[36:40])[0]
ka = struct.unpack('<I', d[12:16])[0]
ra = struct.unpack('<I', d[20:24])[0]
ta = struct.unpack('<I', d[32:36])[0]
osv = struct.unpack('<I', d[44:48])[0]
cmd = d[0x40:0x240].split(b'\0')[0].decode()
print(ps, hex(ka), hex(ra), hex(ta), hex(osv), '"%s"' % cmd)
PY
)
OSVER_NUM=$((OSVER >> 11)); PATCH=$((OSVER & 0x7ff))
OS_STR="$(( (OSVER_NUM >> 14) & 0x7f )).$(( (OSVER_NUM >> 7) & 0x7f )).$(( OSVER_NUM & 0x7f ))"
PATCH_STR="$(printf '%04d-%02d' $((2000 + (PATCH >> 4))) $(( PATCH & 0xf )))"
echo "== template: page=$PAGE kernel_addr=$KADDR ramdisk_addr=$RADDR tags=$TAGS"
echo "== os_version=$OS_STR  os_patch_level=$PATCH_STR  (0x$OSVER)"

# ---- 2. kernel + ramdisk + dtb ----------------------------------------------
if [ "$STOCK_KERNEL" = 1 ]; then
	echo "== kernel: STOCK (from template)"
	python3 - "$TEMPLATE" "$WORK/zImage" "$WORK/ramdisk.gz" "$WORK/dtb.img" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
ks, rs = struct.unpack('<I', d[8:12])[0], struct.unpack('<I', d[16:20])[0]
ps = struct.unpack('<I', d[36:40])[0]
dsz = struct.unpack('<I', d[0x670:0x674])[0]
p2 = ((ks + ps - 1)//ps)*ps; p3 = ((rs + ps - 1)//ps)*ps
open(sys.argv[2], 'wb').write(d[ps:ps+ks])
open(sys.argv[3], 'wb').write(d[ps+p2:ps+p2+rs])
open(sys.argv[4], 'wb').write(d[ps+p2+p3:ps+p2+p3+dsz])
PY
	[ "$OUTNAME" ] || OUTNAME="boot_ctrl-stockkernel.img"
	[ "$DTB_FILE" ] && cp "$DTB_FILE" "$WORK/dtb.img"
else
	echo "== kernel: PityKernel ($KERNEL_DIR/out)"
	cp "$KERNEL_DIR/out/arch/arm64/boot/Image.gz" "$WORK/zImage"
	python3 - "$TEMPLATE" "$WORK/ramdisk.gz" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
ks, rs = struct.unpack('<I', d[8:12])[0], struct.unpack('<I', d[16:20])[0]
ps = struct.unpack('<I', d[36:40])[0]
p2 = ((ks + ps - 1)//ps)*ps
open(sys.argv[2], 'wb').write(d[ps+p2:ps+p2+rs])
PY
	# explicit order: index 0 = v2, index 1 = v1 (dtb_idx=1 on SM8150 v1)
	if [ "$DTB_FILE" ]; then
		echo "== dtb: $DTB_FILE (experiment)"
		cp "$DTB_FILE" "$WORK/dtb.img"
	else
		DTS="$KERNEL_DIR/out/arch/arm64/boot/dts/qcom"
		cat "$DTS/sm8150-v2.dtb" "$DTS/sm8150.dtb" > "$WORK/dtb.img"
	fi
	[ "$OUTNAME" ] || OUTNAME="boot_pity.img"
fi
ls -l "$WORK/zImage" "$WORK/ramdisk.gz" "$WORK/dtb.img"

# ---- 3. pack ----------------------------------------------------------------
python3 "$MKBOOTIMG" \
	--kernel "$WORK/zImage" --ramdisk "$WORK/ramdisk.gz" --dtb "$WORK/dtb.img" \
	--cmdline "$(eval echo "$CMDLINE")" \
	--base 0 --pagesize "$PAGE" \
	--kernel_offset "$KADDR" --ramdisk_offset "$RADDR" --tags_offset "$TAGS" \
	--dtb_offset 0x1f00000 --header_version 2 \
	--os_version "$OS_STR" --os_patch_level "$PATCH_STR" \
	-o "$OUT_DIR/$OUTNAME"

# ---- 4. verify the header matches the template ------------------------------
python3 - "$TEMPLATE" "$OUT_DIR/$OUTNAME" <<'PY'
import struct, sys
def h(p):
    d = open(p, 'rb').read()
    ks = struct.unpack('<I', d[8:12])[0]; rs = struct.unpack('<I', d[16:20])[0]
    return dict(ps=struct.unpack('<I', d[36:40])[0],
                hv=struct.unpack('<I', d[40:44])[0],
                osv=struct.unpack('<I', d[44:48])[0],
                ka=struct.unpack('<I', d[12:16])[0], ra=struct.unpack('<I', d[20:24])[0],
                ta=struct.unpack('<I', d[32:36])[0],
                da=struct.unpack('<Q', d[0x674:0x67c])[0],
                cmd=d[0x40:0x240].split(b'\0')[0],
                hsz=struct.unpack('<I', d[0x66c:0x670])[0],
                ks=ks, rs=rs, dsz=struct.unpack('<I', d[0x670:0x674])[0])
a, b = h(sys.argv[1]), h(sys.argv[2])
ok = True
for k in a:
    if k in ('ks', 'rs', 'dsz'):   # expected to change
        continue
    if a[k] != b[k]:
        ok = False
        print(f"  !! {k}: template={a[k]!r} new={b[k]!r}")
print("== header verified: os_version, addresses, page, cmdline, dtb_addr OK"
      if ok else "== !! check the header")
PY
echo "== done: $OUT_DIR/$OUTNAME"
ls -l "$OUT_DIR/$OUTNAME"
