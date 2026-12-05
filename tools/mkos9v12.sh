#!/bin/sh
# OS-9 Level 1 v1.2 of Dragon Data floppy with DragonDROP and DTerm.
#   tools/mkos9v12.sh BASE.vdk [OUT.vdk]   (default build/os9v12-dragondrop.vdk)
# BASE is the original v1.2 disk (os9l1v12.zip). Adds dragondrop,
# dragonsend, dragonr and dterm (DTerm, DD51 build) to CMDS and a startup
# that asks the time, loads the 6551 driver (/T1, 9600 baud) and goes to
# the 51-column screen. setime is needed: without it the clock does not
# run and the programs wait for ever.
# Needs toolshed (os9) and the modules (os9/build.sh).
set -eu
[ $# -ge 1 ] || { echo "usage: $0 BASE.vdk [OUT.vdk]" >&2; exit 2; }
base=$(realpath "$1")
cd "$(dirname "$0")/.."
out=${2:-build/os9v12-dragondrop.vdk}
os9/build.sh > /dev/null
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp "$base" "$tmp/d.vdk"
for m in dragondrop dragonsend dragonr dterm-dd51; do
    n=${m%-dd51}
    os9 copy -r "build/$m" "$tmp/d.vdk,CMDS/$n"
    os9 attr -e -pe "$tmp/d.vdk,CMDS/$n" > /dev/null
done
printf '%s\r' "printerr /d0/sys/errmsg" "setime </term" "load /d0/cmds/acia51" \
    "xmode /t1 baud=6" "go51" > "$tmp/startup"
os9 del "$tmp/d.vdk,startup"
os9 copy -l -r "$tmp/startup" "$tmp/d.vdk,startup"
cp "$tmp/d.vdk" "$out"
os9 free "$out" | tail -2
echo "$out"
