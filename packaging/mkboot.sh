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

# Strip a Magisk/Kitsune-patched ramdisk back to the stock LineageOS one.
# AnyKernel3 and raw-template packers inherit the template ramdisk, so a
# Kitsune-patched /data/boot template would otherwise leak magiskinit into the
# new image and fight KernelSU-Next.  If .backup/init exists, restore it as
# /init and drop .backup/ + overlay.d/ (+ .backup/.rmlist entries).
sanitize_ramdisk() {
	python3 - "$1" <<'PY'
import gzip, lzma, subprocess, sys

path = sys.argv[1]
raw = open(path, 'rb').read()
if raw[:2] == b'\x1f\x8b':
    comp = 'gzip'
    data = gzip.decompress(raw)
elif raw[:4] == b'\x04\x22\x4d\x18':
    comp = 'lz4'
    data = subprocess.check_output(['lz4', '-d', '-c'], input=raw)
elif raw[:6] == b'\xfd7zXZ\x00':
    comp = 'xz'
    data = lzma.decompress(raw)
elif raw[:6] in (b'070701', b'070702'):
    comp = 'raw'
    data = raw
else:
    raise SystemExit('!! unsupported ramdisk format: %r' % raw[:4])

def parse(buf):
    off = 0
    out = []
    while True:
        if buf[off:off + 6] not in (b'070701', b'070702'):
            raise SystemExit('!! invalid cpio magic at %d' % off)
        hdr = buf[off:off + 110]
        vals = [int(hdr[6 + i * 8:6 + (i + 1) * 8], 16) for i in range(13)]
        ino, mode, uid, gid, nlink, mtime, size, dmaj, dmin, rmaj, rmin, namesize, check = vals
        name = buf[off + 110:off + 110 + namesize - 1].decode('utf-8', 'surrogateescape')
        p = (off + 110 + namesize + 3) & ~3
        filedata = buf[p:p + size]
        end = (p + size + 3) & ~3
        out.append(dict(name=name, ino=ino, mode=mode, uid=uid, gid=gid,
                        nlink=nlink, mtime=mtime, data=filedata, raw=buf[off:end]))
        off = end
        if name == 'TRAILER!!!':
            break
    return out

def pack_entry(e, name, data):
    nb = name.encode('utf-8', 'surrogateescape') + b'\0'
    vals = [e['ino'], e['mode'], e['uid'], e['gid'], e['nlink'],
            e['mtime'], len(data), 0, 0, 0, 0, len(nb), 0]
    hdr = b'070701' + b''.join(b'%08x' % v for v in vals)
    out = hdr + nb
    out += b'\0' * ((-len(out)) % 4)
    out += data
    out += b'\0' * ((-len(data)) % 4)
    return out

entries = parse(data)
by_name = {e['name']: e for e in entries}
rmnames = set()
if '.backup/.rmlist' in by_name:
    for item in by_name['.backup/.rmlist']['data'].split(b'\0'):
        if item:
            rmnames.add(item.decode('utf-8', 'surrogateescape'))

dirty = ('.backup' in by_name or 'overlay.d' in by_name or
         any(e['name'].startswith('.backup/') or e['name'].startswith('overlay.d/')
             for e in entries) or
         ('init' in by_name and b'magisk' in by_name['init']['data'].lower()))
if not dirty:
    print('== ramdisk: clean (no Magisk/Kitsune leftovers)')
    raise SystemExit(0)

backup_init = by_name.get('.backup/init')
if backup_init is None:
    raise SystemExit('!! dirty ramdisk without .backup/init; cannot restore init safely')

def drop(name):
    return (name in rmnames or name == '.backup' or name.startswith('.backup/') or
            name == 'overlay.d' or name.startswith('overlay.d/'))

out = bytearray()
saw_init = False
for e in entries:
    n = e['name']
    if n == 'TRAILER!!!':
        out += e['raw']
        break
    if drop(n):
        continue
    if n == 'init':
        out += pack_entry(backup_init, 'init', backup_init['data'])
        saw_init = True
        continue
    out += e['raw']
if not saw_init:
    raise SystemExit('!! dirty ramdisk has no init entry')

newdata = bytes(out)
if b'magisk' in newdata.lower() or b'kitsune' in newdata.lower():
    raise SystemExit('!! sanitized ramdisk still contains Magisk/Kitsune strings')

if comp == 'gzip':
    newraw = gzip.compress(newdata, compresslevel=9, mtime=0)
elif comp == 'lz4':
    newraw = subprocess.check_output(['lz4', '-9', '-c'], input=newdata)
elif comp == 'xz':
    newraw = lzma.compress(newdata, format=lzma.FORMAT_XZ)
else:
    newraw = newdata
open(path, 'wb').write(newraw)
print('== ramdisk: sanitized Magisk/Kitsune -> stock init (%d -> %d bytes)' %
      (len(raw), len(newraw)))
PY
}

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
echo "== os_version=$OS_STR  os_patch_level=$PATCH_STR  ($OSVER)"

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
sanitize_ramdisk "$WORK/ramdisk.gz"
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
if not ok:
    raise SystemExit(1)
PY

# ---- 5. verify the ramdisk is free of Magisk/Kitsune -----------------------
python3 - "$OUT_DIR/$OUTNAME" <<'PY'
import gzip, struct, sys
d = open(sys.argv[1], 'rb').read()
ps = struct.unpack('<I', d[36:40])[0]
ks = struct.unpack('<I', d[8:12])[0]
rs = struct.unpack('<I', d[16:20])[0]
off = ps + ((ks + ps - 1) // ps) * ps
rd = d[off:off + rs]
try:
    dec = gzip.decompress(rd)
except Exception:
    dec = rd
low = dec.lower()
if b'magisk' in low or b'kitsune' in low:
    raise SystemExit('!! new boot.img ramdisk still contains Magisk/Kitsune')
print('== ramdisk verified: clean (no Magisk/Kitsune)')
PY
echo "== done: $OUT_DIR/$OUTNAME"
ls -l "$OUT_DIR/$OUTNAME"
