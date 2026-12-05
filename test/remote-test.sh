#!/bin/bash
# DragonR test in XRoar: put/get of several sizes, exists, screen, type.
#   test/remote-test.sh [dragondos|ddos10|hdbdos|common]
# common = build/dragon-common.img (tools/mkcommon.sh): HDB-DOS drive 0
# after the NitrOS-9 partition, with the NitrOS-9 kernel on its track 34.
# dragondos = the XRoar "dragondos" cartridge (DOSplus 4.9B here),
# ddos10 = Dragon Data DragonDOS 1.0 (DDOSROM= another ROM)
# Needs XRoar_Ferpect (the modem) and the Dragon ROMs.
set -u
cd "$(dirname "$0")/.."
DOS=${1:-dragondos}
XROAR=${XROAR:-$HOME/Work/XRoar_Ferpect/build/src/xroar}
DD=${DRAGONDROP:-$PWD/pc/dist/dragondrop}
run=$(mktemp -d /tmp/ddt.XXXX)
export XDG_RUNTIME_DIR=$run
fails=0
ok()   { echo "OK    $*"; }
fail() { echo "FALLO $*"; fails=$((fails + 1)); }

dragon/build.sh > /dev/null || exit 99
PORT=${PORT:-16807}
cp build/DRAGONR.BIN "$run/"; cp build/dragonr.decb "$run/drdecb.bin"
tools/patchhost.py "$run/DRAGONR.BIN" 127.0.0.1:$((PORT + 2))
tools/patchhost.py "$run/drdecb.bin" 127.0.0.1:$((PORT + 2))
case $DOS in
dragondos|ddos10)
    rom=(-cart dragondos)
    [ $DOS = ddos10 ] && rom=(-cart-type dragondos -cart-rom ${DDOSROM:-ddos10})
    dgndos dskinit "$run/t.dsk"
    dgndos copy "$run/DRAGONR.BIN" "$run/t.dsk,DRAGONR.BIN"
    media=("${rom[@]}" -load-fd0 "$run/t.dsk")
    load='LOAD"DRAGONR.BIN"' ;;
hdbdos)
    tools/mkhdbdos.sh build > /dev/null
    truncate -s 32M "$run/t.img"
    media=(-cart-type ide -cart-rom build/hdbdos-ff50.rom -load-hd0 "$run/t.img"
           -load "$run/drdecb.bin")
    load='DSKINI0' ;;
common)
    cp build/dragon-common.img "$run/t.img"
    tools/patchhost.py "$run/t.img" 127.0.0.1:$((PORT + 2))   # DRAGONR.BIN on drive 0
    media=(-cart-type ide -cart-rom build/hdbdos-common.rom -load-hd0 "$run/t.img") ;;
esac

setsid "$DD" serve --port $PORT --bind 127.0.0.1 --no-ap --no-announce -v > "$run/server.log" 2>&1 &
srv=$!
xr=
trap 'kill $xr $srv 2>/dev/null; wait 2>/dev/null' EXIT
case $DOS in
dragondos|ddos10) typed=" \rCLEAR 200,&H73FF\r$load\rEXEC\r" ;;
hdbdos)    typed=" \rCLEAR 200,&H73FF\rDSKINI0\rY\rEXEC &H7400\r" ;;
common)    typed=' \rRUN"DRAGONR"\r' ;;
esac
setsid "$XROAR" -m dragon64 -ui ${XUI:-null} -ao null "${media[@]}" -type "$typed" > "$run/xroar.log" 2>&1 &
xr=$!
sleep 1
for _ in $(seq 60); do
    "$DD" remote info 2>/dev/null | grep -q '"agent":"DRAGON"' && break
    sleep 0.5
done
"$DD" remote info | grep -q '"connected":true' && ok "conecta" || { fail "no conecta"; cat "$run/server.log"; exit 1; }

"$DD" remote type 'CLS\n10 FOR I=1 TO 3:PRINT "LINEA";I*7:NEXT\nRUN\n' > /dev/null
"$DD" remote screen > "$run/screen.txt"
grep -q "LINEA 21" "$run/screen.txt" && ok "teclear y leer la pantalla" || { fail "pantalla"; cat "$run/screen.txt"; }

for n in 0 1 255 256 257 771 5000 20000; do
    head -c $n /dev/urandom > "$run/f$n.bin"
    t0=$(date +%s.%N)
    "$DD" remote put "$run/f$n.bin" "F$n.DAT" -o > /dev/null || fail "put $n"
    t1=$(date +%s.%N)
    "$DD" remote get "F$n.DAT" "$run/b$n.bin" > /dev/null || fail "get $n"
    t2=$(date +%s.%N)
    if cmp -s "$run/f$n.bin" "$run/b$n.bin"; then
        ok "$n bytes (put $(awk "BEGIN{printf \"%.1f\", $t1-$t0}") s, get $(awk "BEGIN{printf \"%.1f\", $t2-$t1}") s)"
    else
        fail "$n bytes distintos"
    fi
done
"$DD" remote put "$run/f1.bin" F1.DAT > /dev/null 2>&1 && fail "sobrescribe sin -o" || ok "no sobrescribe sin -o"
"$DD" remote get NOESTA.DAT "$run/x" > /dev/null 2>&1 && fail "get de un archivo que no existe" || ok "get de un archivo que no existe"
"$DD" remote screen > "$run/end.txt"
"$DD" remote type 'PRINT 6*7\n' > /dev/null; sleep 1
"$DD" remote screen > "$run/last.txt"; grep -q "^ 42" "$run/last.txt" && ok "sigue respondiendo" || { fail "no responde al final"; tail -5 "$run/last.txt"; }
if [ $DOS = common ]; then   # the files must not touch the NitrOS-9 kernel track
    kill $xr; wait $xr 2>/dev/null; xr=
    python3 - "$run/t.img" ${NITROS9DIR:-$HOME/Work/nitros9}/recipes/d64/ide/kerneltrack <<'PY' \
        && ok "pista del núcleo intacta" || fail "pista del núcleo cambiada"
import sys
img = open(sys.argv[1], "rb"); k = open(sys.argv[2], "rb").read()
img.seek(0); ofs = int.from_bytes(img.read(3), "big") // 2   # DD.TOT / 2
start = (ofs + 34 * 18) * 512               # HDB-DOS drive 0, track 34
got = b""
for i in range(18):
    img.seek(start + i * 512); got += img.read(256)
sys.exit(got[:len(k)] != k)
PY
fi
echo "--- pantalla al final"; cat "$run/end.txt"
[ $fails = 0 ] && echo "TODO BIEN" || echo "$fails FALLOS (registros en $run)"
exit $fails
