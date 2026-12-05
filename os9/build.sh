#!/bin/sh
# Build the NitrOS-9 / OS-9 modules dragondrop, dragonsend and dragonr,
# and dterm-dd51 (DTerm of nitros9 for OS-9 Level 1 v1.2 of Dragon Data).
# Needs lwasm and the NitrOS-9 sources (NITROS9DIR, default ~/Work/nitros9).
set -e
cd "$(dirname "$0")"
N=${NITROS9DIR:-$HOME/Work/nitros9}
mkdir -p ../build
AS="lwasm --no-warn=ifp1 --6809 --format=os9 --pragma=pcaspcr,nosymbolcase,condundefzero,undefextern,dollarnotlocal,noforwardrefmax -I$N/level1/d64 -I$N/defs -DD64=1 -DNOS9VER=3 -DNOS9MAJ=3 -DNOS9MIN=0"
$AS -DSEND=0 -DREMOTE=0 -DDEBUG=${DEBUG:-0} -o ../build/dragondrop ddrop.asm
$AS -DSEND=0 -DREMOTE=1 -DDEBUG=${DEBUG:-0} -o ../build/dragonr ddrop.asm
$AS -DSEND=1 -DREMOTE=0 -o ../build/dragonsend ddrop.asm
if [ -f "$N/level1/cmds/dterm.asm" ]; then
    $AS -I$N/level1/d64/modules -DDD51=1 -o ../build/dterm-dd51 "$N/level1/cmds/dterm.asm"
fi
ls -l ../build/dragondrop ../build/dragonr ../build/dragonsend ../build/dterm-dd51
