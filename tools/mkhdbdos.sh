#!/bin/sh
# Build HDB-DOS 1.5 LBA for the Dragon with the IDE base at $FF50 (the
# XRoar IDE cartridge), and an empty hard disk image if asked.
#   tools/mkhdbdos.sh [OUTDIR] [DISK.img SIZE_MB]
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
make -s -C "$tmp/hdbdos" hdblbadgn.rom >/dev/null
cp "$tmp/hdbdos/hdblbadgn.rom" "$OUT/hdbdos-ff50.rom"
echo "$OUT/hdbdos-ff50.rom"
if [ $# -ge 3 ]; then
	# XRoar takes a raw .img (512-byte sectors); a .ide needs a header.
	[ -e "$2" ] || truncate -s "${3}M" "$2"
	echo "$2"
fi
