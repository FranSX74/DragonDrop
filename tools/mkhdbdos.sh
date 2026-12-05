#!/bin/sh
# Build HDB-DOS 1.5 LBA for the Dragon with the IDE base at $FF50 (the
# XRoar IDE cartridge), and an empty hard disk image if asked.
#   tools/mkhdbdos.sh [OUTDIR] [DISK.img SIZE_MB]
# HDBOFS=N (IDE sectors): the HDB-DOS drives start at sector N, after a
# NitrOS-9 partition; the ROM is then hdbdos-ff50-oN.rom.
# Needs the toolshed sources (TOOLSHED=~/Work/toolshed) and lwasm.
set -eu
TOOLSHED=${TOOLSHED:-$HOME/Work/toolshed}
OUT=${1:-build}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -r "$TOOLSHED/hdbdos" "$TOOLSHED/cocoroms" "$tmp/"
# The real Glenside/SuperIDE default for HDB-DOS is $FF70; XRoar uses $FF50.
sed -i 's/^DATAADDR       equ       \$FF70$/DATAADDR       equ       $FF50/' "$tmp/hdbdos/hdbdos.asm"
grep -q '^DATAADDR       equ       \$FF50' "$tmp/hdbdos/hdbdos.asm"
rom=hdbdos-ff50.rom
if [ -n "${HDBOFS:-}" ]; then
	hi=$(printf '$%02X' $((HDBOFS >> 16))); lo=$(printf '$%04X' $((HDBOFS & 0xFFFF)))
	sed -i "s/^HDBHI          fcb       \$00 /HDBHI          fcb       $hi /; s/^HDBLO          fdb       \$0000 /HDBLO          fdb       $lo /" "$tmp/hdbdos/hdbdos.asm"
	grep -q "^HDBHI          fcb       \\$hi " "$tmp/hdbdos/hdbdos.asm"
	grep -q "^HDBLO          fdb       \\$lo " "$tmp/hdbdos/hdbdos.asm"
	rom=hdbdos-ff50-o$HDBOFS.rom
fi
make -s -C "$tmp/hdbdos" hdblbadgn.rom >/dev/null
cp "$tmp/hdbdos/hdblbadgn.rom" "$OUT/$rom"
echo "$OUT/$rom"
if [ $# -ge 3 ]; then
	# XRoar takes a raw .img (512-byte sectors); a .ide needs a header.
	[ -e "$2" ] || truncate -s "${3}M" "$2"
	echo "$2"
fi
