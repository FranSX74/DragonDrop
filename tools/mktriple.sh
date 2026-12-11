#!/bin/sh
# Build the Dragon 64 HDB-DOS / OS-9 / NitrOS-9 disk from a local Eurohard VDK.
set -eu
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "Usage: $0 OS9-V2.0.vdk-or-zip [OUTDIR]" >&2
    exit 2
fi

legacy=$(realpath "$1")
out=
if [ "$#" -eq 2 ]; then out=$(realpath -m "$2"); fi
cd "$(dirname "$0")/.."
out=${out:-"$PWD/build/dragon-triple"}
n9=$(realpath "${NITROS9DIR:-$HOME/Work/nitros9}")
term=$(realpath "${DRAGONTERMDIR:-$HOME/Work/DragonTerm}")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

dragon/build.sh > /dev/null
os9/build.sh > /dev/null
"$term/build-80.sh"
"$term/build-os9.sh"
"$term/build-os9-video.sh"

ide="$n9/recipes/d64/ide"
make -s -C "$ide" NITROS9DIR="$n9" OS9LSNS=262144 DSKIMAGE="$scratch/nitros.img" > /dev/null

assemble() {
    lwasm --no-warn=ifp1 --6809 --format=os9 \
        --pragma=pcaspcr,nosymbolcase,condundefzero,undefextern,dollarnotlocal,noforwardrefmax \
        -I"$n9/defs" -DD64=1 -DNOS9VER=3 -DNOS9MAJ=3 -DNOS9MIN=0 "$@"
}
assemble -I"$n9/level1/d64" -DIDE=1 -DPARTLBA=0 -o"$scratch/boot-classic" os9/bootide.asm
assemble -I"$n9/level1/d64" -DIDE=1 -DPARTLBA=131072 -o"$scratch/boot-nitros" os9/bootide.asm
archive="$n9/archive/drivers/ide"
assemble -I"$archive" -DLevel=1 -DH6309=0 -o"$scratch/ccide" "$archive/ccide.asm"
assemble -I"$archive" -DLevel=1 -DH6309=0 -o"$scratch/h0" "$archive/idedesc.asm"

for dev in dd i0; do
    default=0
    [ "$dev" != dd ] || default=1
    assemble -I"$n9/level1/d64" -DIDE=1 -DDD="$default" -DITSOFS1=2 \
        -o"$scratch/$dev" "$n9/level1/modules/superdesc.asm"
done

HDBOFS=262144 tools/mkhdbdos.sh "$scratch" > /dev/null
python3 tools/mktriple.py "$legacy" "$n9" "$term" "$scratch" "$out"
install -m 755 tools/arrancar-triple.sh "$out/arrancar.sh"
install -m 644 tools/triple.conf "$out/triple.conf"
install -m 644 docs/disco-triple.md "$out/LEEME.md"
