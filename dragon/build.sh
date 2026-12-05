#!/bin/sh
# Build the Dragon programs into build/:
#   DRAGONR.BIN  DragonDOS binary        dragonr.dgn.bin
#   dragonr.decb RS-DOS (HDB-DOS) binary
#   dragon.dsk   DragonDOS disk with the programs and the BASIC loaders
#                (dragon/*.BAS, tokenized: saved from a Dragon with DOSplus)
#   dragonr.cas  cassette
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
