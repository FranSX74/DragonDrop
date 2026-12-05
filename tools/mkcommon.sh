#!/bin/sh
# One IDE hard disk image for the Dragon 64 with NitrOS-9 and HDB-DOS.
#   tools/mkcommon.sh [SIZE_MB [HDB_DRIVES]]     (default 64 MB, 2 drives)
# Makes build/dragon-common.img and build/hdbdos-common.rom.
# An HDB-DOS drive is always 630 sectors (157 KB, the RS-DOS format), so
# NitrOS-9 gets all the rest of the disk.
#
# Layout (512-byte IDE sectors):
#   0 .. N-1   NitrOS-9 partition (recipes/d64/ide of ~/Work/nitros9, made
#              here with make OS9LSNS=2N), two
#              256-byte sectors in each IDE sector; /DD on NitrOS-9
#   N ..       HDB-DOS drives, 630 IDE sectors each, 256 bytes used in each.
#              Drive 0 is build/hdbdos.dsk (DragonR, DTerm51, loaders) with
#              the NitrOS-9 kernel track on track 34: DOS in HDB-DOS boots
#              NitrOS-9. The other drives are empty (DSKINI).
#   (N = SIZE_MB*2048 - HDB_DRIVES*630)
# The HDB-DOS ROM is built with its offset set to N.
# Needs: build/hdbdos.dsk and the OS-9 modules (dragon/build.sh,
# os9/build.sh), the nitros9 sources (this makes recipes/d64/ide),
# toolshed (os9, decb) and lwasm.
set -eu
cd "$(dirname "$0")/.."
MB=${1:-64}
NHDB=${2:-2}
N9=${NITROS9DIR:-$HOME/Work/nitros9}/recipes/d64/ide
part=$N9/l1_d64_ide_hr.os9
ofs=$((MB * 2048 - NHDB * 630))
lsns=$((ofs * 2))
rm -f "$part"
make -s -C "$N9" NITROS9DIR="${NITROS9DIR:-$HOME/Work/nitros9}" OS9LSNS=$lsns > /dev/null
[ $(($(wc -c < "$part") / 256)) = $lsns ] || { echo "NitrOS-9 partition: wrong size" >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# NitrOS-9: add the DragonDROP commands
cp "$part" "$tmp/os9.dsk"
for m in dragondrop dragonsend dragonr; do
    os9 copy -r "build/$m" "$tmp/os9.dsk,CMDS/$m"
    os9 attr -e -pe "$tmp/os9.dsk,CMDS/$m" > /dev/null
done

# HDB-DOS drive 0: kernel track on track 34, its two granules (66, 67)
# marked in use so that RS-DOS never writes there
cp build/hdbdos.dsk "$tmp/hdb0.dsk"
decb dskini "$tmp/empty.dsk"
python3 - "$tmp/hdb0.dsk" "$N9/kerneltrack" <<'PY'
import sys
d = bytearray(open(sys.argv[1], "rb").read())
k = open(sys.argv[2], "rb").read()
assert len(k) <= 18 * 256 and k[:2] == b"OS", "bad kernel track"
fat = 307 * 256                      # track 17, sector 2
for g in (66, 67):
    assert d[fat + g] in (0xFF, 0xC9), "track 34 of drive 0 is in use"
    d[fat + g] = 0xC9                # last granule, 9 sectors used
t34 = 34 * 18 * 256
d[t34:t34 + 18 * 256] = k.ljust(18 * 256, b"\0")
open(sys.argv[1], "wb").write(d)
PY

HDBOFS=$ofs tools/mkhdbdos.sh build > /dev/null
mv "build/hdbdos-ff50-o$ofs.rom" build/hdbdos-common.rom
python3 - "$tmp/os9.dsk" "$tmp/hdb0.dsk" "$tmp/empty.dsk" build/dragon-common.img $MB <<'PY'
import sys
os9, hdb0, empty, out, mb = sys.argv[1:6]
total = int(mb) << 11                # IDE sectors
with open(out, "wb") as f:
    f.write(open(os9, "rb").read())
    used = f.tell() // 512
    drives = (total - used) // 630
    assert drives >= 1
    for i in range(drives):
        d = open(hdb0 if i == 0 else empty, "rb").read()
        assert len(d) == 630 * 256
        f.write(b"".join(d[j:j + 256] + bytes(256) for j in range(0, len(d), 256)))
    f.truncate(total * 512)
print(f"{out}: NitrOS-9 {used} IDE sectors, HDB-DOS drives 0-{drives - 1} from sector {used}")
PY
echo build/hdbdos-common.rom
