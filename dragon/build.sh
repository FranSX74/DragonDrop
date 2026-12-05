#!/bin/sh
# Build the Dragon programs into build/:
#   DRAGONR.BIN  DragonDOS binary        dragonr.dgn.bin
#   dragonr.decb RS-DOS (HDB-DOS) binary
#   dragon.dsk   DragonDOS disk with the programs and the BASIC loaders
#                (dragon/*.BAS, tokenized: saved from a Dragon with DOSplus)
#   dragonr.cas  cassette
#   hdbdos.dsk   RS-DOS disk for HDB-DOS with DRAGONR.BIN, DTERM51.BIN and ASCII loaders
#   hdbdos.img   the same, as a 32 MB IDE image (drive 0)
set -e
cd "$(dirname "$0")/.."
mkdir -p build
LW="lwasm --6809 --pragma=nosymbolcase"
for p in dragonr; do
    P=$(echo $p | tr a-z A-Z)
    $LW --format=raw -o build/$p.raw --list=build/$p.lst dragon/$p.asm
    $LW --format=decb -o build/$p.decb dragon/$p.asm
    org=$(awk '/^ *CODEORG +equ/ {print $3; exit}' dragon/$p.asm | tr -d '$')
    python3 - build/$p.raw build/$P.BIN "$org" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
org = int(sys.argv[3], 16)
h = bytes([0x55, 0x02]) + struct.pack(">HHH", org, len(d), org) + b"\xAA"
open(sys.argv[2], "wb").write(h + d)
PY
    bin2cas.pl -B -l 0x$org -e 0x$org -n $P -o build/$p.cas build/$p.raw
done
rm -f build/dragon.dsk
dgndos dskinit build/dragon.dsk
for f in build/*.BIN dragon/*.BAS; do dgndos copy "$f" build/dragon.dsk,$(basename "$f") > /dev/null; done
ls -la build
# HDB-DOS (RS-DOS format): binary and ASCII BASIC loaders. As a hard disk
# image it is drive 0 (pad it: truncate -s 32M).
rm -f build/hdbdos.dsk
decb dskini build/hdbdos.dsk
decb copy -2 -b build/dragonr.decb build/hdbdos.dsk,DRAGONR.BIN
for f in dragon/hdb/*.BAS; do decb copy -0 -a -l "$f" build/hdbdos.dsk,$(basename "$f"); done
# DTerm51 (~/Work/dterm51, terminal at $4800-$77FF) as an RS-DOS binary,
# with a loader that first unhooks DragonR (it sits at $7400, inside the
# DTerm51 screen): it copies back the old RVEC4/RVEC17 jumps.
D51=${DTERM51DIR:-$HOME/Work/dterm51}
if [ -f "$D51/dterm51.raw" ]; then
    python3 - "$D51/dterm51.raw" build/dterm51.decb <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(b"\0" + struct.pack(">HH", len(d), 0x4800) + d
                              + b"\xff\0\0" + struct.pack(">H", 0x4800))
PY
    decb copy -2 -b build/dterm51.decb build/hdbdos.dsk,DTERM51.BIN
    adr() { awk -v s="$1" '$4 == s {print $1; exit}' build/dragonr.lst; }
    oh=$(adr oldhook); oe=$(adr olderr)
    [ -n "$oh" ] && [ -n "$oe" ] || { echo "no oldhook/olderr in dragonr.lst" >&2; exit 1; }
    printf '%s\n' "10 REM DTERM51 FOR HDB-DOS" \
        "20 IF PEEK(&H7402)<>68 THEN 40" \
        "30 FOR I=0 TO 2:POKE &H16A+I,PEEK(&H$oh+I):POKE &H18E+I,PEEK(&H$oe+I):NEXT:POKE &H7402,0" \
        "40 CLEAR 200,&H47FF:LOADM\"DTERM51\":EXEC &H4800" > build/DTERM.BAS
    decb copy -0 -a -l build/DTERM.BAS build/hdbdos.dsk,DTERM.BAS
else
    echo "no $D51/dterm51.raw: DTerm51 left out" >&2
fi
decb dir build/hdbdos.dsk
# hdbdos.img: the same disk as an IDE hard disk image for HDB-DOS, which
# keeps each 256-byte sector in the first half of a 512-byte sector.
python3 - build/hdbdos.dsk build/hdbdos.img <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
out = b"".join(d[i:i + 256] + bytes(256) for i in range(0, len(d), 256))
open(sys.argv[2], "wb").write(out.ljust(32 << 20, b"\0"))
PY
