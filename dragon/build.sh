#!/bin/sh
# Build the Dragon programs into build/:
#   DRAGONR.BIN  DragonDOS binary        dragonr.dgn.bin
#   dragonr.decb RS-DOS (HDB-DOS) binary
#   dragon.dsk   DragonDOS disk with the programs and the BASIC loaders
#                (dragon/*.BAS, tokenized: saved from a Dragon with DOSplus)
#   dragonr.cas  cassette
#   hdbdos.dsk   RS-DOS disk for HDB-DOS with DRAGONR.BIN and ASCII loaders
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
decb dir build/hdbdos.dsk
# hdbdos.img: the same disk as an IDE hard disk image for HDB-DOS, which
# keeps each 256-byte sector in the first half of a 512-byte sector.
python3 - build/hdbdos.dsk build/hdbdos.img <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
out = b"".join(d[i:i + 256] + bytes(256) for i in range(0, len(d), 256))
open(sys.argv[2], "wb").write(out.ljust(32 << 20, b"\0"))
PY
