#!/bin/sh
# Copy dragondrop, dragonsend and dragonr into the CMDS of a copy of
# an OS-9 / NitrOS-9 disk.
#   os9/mkdisk.sh BASE.dsk|BASE.vdk [OUT]
# Default OUT: build/<name of BASE>-dragondrop.<ext>
# Needs toolshed (os9). Build the modules first with os9/build.sh.
set -e
[ $# -ge 1 ] || { echo "usage: $0 BASE.dsk [OUT]" >&2; exit 2; }
cd "$(dirname "$0")/.."
base=$1
ext=${base##*.}
out=${2:-build/$(basename "${base%.*}")-dragondrop.$ext}
cp "$base" "$out"
for m in dragondrop dragonsend dragonr; do
    os9 del "$out,CMDS/$m" 2>/dev/null || true
    os9 copy -r "build/$m" "$out,CMDS/$m"
    os9 attr -e -pe "$out,CMDS/$m" > /dev/null
done
echo "$out"
