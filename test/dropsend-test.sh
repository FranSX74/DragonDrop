#!/bin/bash
# DragonSend and DragonDrop in XRoar with DragonDOS:
#   DragonSend sends DRAGONR.BIN to the PC inbox; DragonDrop takes two
#   files from the PC queue; remote get brings them back to compare.
set -u
cd "$(dirname "$0")/.."
XROAR=${XROAR:-$HOME/Work/XRoar_Ferpect/build/src/xroar}
DD=${DRAGONDROP:-$PWD/pc/dist/dragondrop}
PORT=${PORT:-16807}
run=$(mktemp -d /tmp/ddt.XXXX)
export XDG_RUNTIME_DIR=$run XDG_CONFIG_HOME=$run/cfg
mkdir -p "$run/cfg/dragondrop" "$run/inbox"
echo "{\"inbox\": \"$run/inbox\"}" > "$run/cfg/dragondrop/config.json"
fails=0
ok()   { echo "OK    $*"; }
fail() { echo "FALLO $*"; fails=$((fails + 1)); }

dragon/build.sh > /dev/null || exit 99
cp build/DRAGONR.BIN "$run/"
tools/patchhost.py "$run/DRAGONR.BIN" 127.0.0.1:$((PORT + 2))
dgndos dskinit "$run/t.dsk" > /dev/null
dgndos copy "$run/DRAGONR.BIN" "$run/t.dsk,DRAGONR.BIN" > /dev/null

setsid "$DD" serve --port $PORT --bind 127.0.0.1 --no-ap --no-announce -v > "$run/server.log" 2>&1 &
srv=$!
typed=$' \rCLEAR 200,&H73FF\rLOAD"DRAGONR.BIN"\rEXEC&H7409\rDRAGONR.BIN\r\r\r\rEXEC&H7406\r'
setsid "$XROAR" -m dragon64 -ui ${XUI:-null} -ao null -cart dragondos -load-fd0 "$run/t.dsk" -type "$typed" > "$run/xroar.log" 2>&1 &
xr=$!
trap 'kill $xr $srv 2>/dev/null; wait 2>/dev/null' EXIT

for _ in $(seq 60); do [ -f "$run/inbox/DRAGONR.BIN" ] && break; sleep 0.5; done
cmp -s "$run/inbox/DRAGONR.BIN" "$run/DRAGONR.BIN" && ok "DragonSend: DRAGONR.BIN en la bandeja" || fail "DragonSend"

head -c 771 /dev/urandom > "$run/hola.dat"
head -c 3000 /dev/urandom > "$run/otro.bin"
"$DD" send "$run/hola.dat" "$run/otro.bin" > /dev/null
for _ in $(seq 120); do
    [ "$("$DD" status | grep -c ' ok ')" -ge 2 ] && break
    sleep 0.5
done
"$DD" status | grep -c ' ok ' | grep -q 2 && ok "DragonDrop: la cola se vacía" || { fail "DragonDrop: cola"; "$DD" status; }
"$DD" remote get HOLA.DAT "$run/b1" > /dev/null && cmp -s "$run/hola.dat" "$run/b1" && ok "HOLA.DAT idéntico" || fail "HOLA.DAT"
"$DD" remote get OTRO.BIN "$run/b2" > /dev/null && cmp -s "$run/otro.bin" "$run/b2" && ok "OTRO.BIN idéntico" || fail "OTRO.BIN"
"$DD" remote screen > "$run/screen.txt"
grep -q "OTRO.BIN .* OK" "$run/screen.txt" && ok "pantalla de DragonDrop" || fail "pantalla"
grep -q "SN ERROR" "$run/screen.txt" && fail "SN ERROR en pantalla" || true
echo "--- pantalla"; cat "$run/screen.txt"
[ $fails = 0 ] && echo "TODO BIEN" || echo "$fails FALLOS (registros en $run)"
exit $fails
