#!/bin/bash
# NitrOS-9 test in XRoar: dragonsend at boot, then dragondrop with
# put/get of several sizes, all 256 byte values, exists, missing file.
#   test/os9-test.sh
# Needs XRoar_Ferpect (the modem), the NitrOS-9 Dragon 64 disk
# (OS9DSK, default the d64 floppy recipe of ~/Work/nitros9) and toolshed.
# OS9DSK=build/dragon-common.img: the IDE hard disk of tools/mkcommon.sh,
# booted with DOS from HDB-DOS (HDBROM, default build/hdbdos-ff50-o65536.rom).
set -u
cd "$(dirname "$0")/.."
XROAR=${XROAR:-$HOME/Work/XRoar_Ferpect/build/src/xroar}
DD=${DRAGONDROP:-$PWD/pc/dist/dragondrop}
OS9DSK=${OS9DSK:-$HOME/Work/nitros9/recipes/d64/floppy/l1_d64_hr_40d.dsk}
run=$(mktemp -d /tmp/ddo.XXXX)
export XDG_RUNTIME_DIR=$run XDG_CONFIG_HOME=$run/cfg
mkdir -p "$run/cfg/dragondrop" "$run/inbox"
echo "{\"inbox\":\"$run/inbox\"}" > "$run/cfg/dragondrop/config.json"
fails=0
ok()   { echo "OK    $*"; }
fail() { echo "FALLO $*"; fails=$((fails + 1)); }

os9/build.sh > /dev/null || exit 99
PORT=${PORT:-16807}
H=127.0.0.1:${DIALPORT:-$((PORT + 2))}  # DIALPORT: through a proxy
d=$run/t.${OS9DSK##*.}
cp "$OS9DSK" "$d"
for m in dragondrop dragonsend; do
    os9 copy -r build/$m "$d,CMDS/$m" && os9 attr -e -pe "$d,CMDS/$m" > /dev/null
done
python3 -c 'import sys; sys.stdout.buffer.write(bytes(range(256))*2)' > "$run/all.bin"
head -c 3000 /dev/urandom > "$run/up.bin"
os9 copy -r "$run/all.bin" "$d,ALL.BIN"
os9 copy -r "$run/up.bin" "$d,UP.BIN"
# OS-9 v1.2 of Dragon Data: OS9PRE='setime 86/01/01 00:00:00\rload /d0/cmds/acia51\r'
case $OS9DSK in
*.img) dev=/dd; media=(-cart-type ide -cart-rom "${HDBROM:-build/hdbdos-ff50-o65536.rom}" -load-hd0 "$d"); boot=' DOS\r' ;;
*)     dev=/d0; media=(-cart dragondos -load-fd0 "$d"); boot=' BOOT\r' ;;
esac
printf "${OS9PRE:-}"'chd '$dev'\rdragonsend %s ALL.BIN UP.BIN\rdragondrop %s\r' "$H" "$H" > "$run/startup"
os9 del "$d,startup"; os9 copy -r "$run/startup" "$d,startup"

setsid "$DD" serve --port $PORT --bind 127.0.0.1 --no-ap --no-announce -v > "$run/server.log" 2>&1 &
srv=$!
xr=
trap 'kill $xr $srv 2>/dev/null; wait 2>/dev/null' EXIT
gdb=(); [ -n "${GDBPORT:-}" ] && gdb=(-gdb -gdb-ip 127.0.0.1 -gdb-port $GDBPORT -gdb-pseudo-regs)
setsid "$XROAR" -m dragon64 -ui ${XUI:-null} -ao null "${gdb[@]}" "${media[@]}" \
    -type "$boot" > "$run/xroar.log" 2>&1 &
xr=$!
sleep 1
for _ in $(seq 240); do [ -f "$run/inbox/UP.BIN" ] && break; sleep 0.5; done
sleep 4
for _ in $(seq 120); do
    "$DD" remote info 2>/dev/null | grep -q '"agent":"DRAGON OS-9","connected":true' && break
    sleep 0.5
done
"$DD" remote info | grep -q '"connected":true' && ok "conecta" || { fail "no conecta"; cat "$run/server.log"; exit 1; }

# What dragonsend sent at boot
cmp -s "$run/all.bin" "$run/inbox/ALL.BIN" && ok "dragonsend ALL.BIN (256 valores)" || fail "dragonsend ALL.BIN"
cmp -s "$run/up.bin" "$run/inbox/UP.BIN" && ok "dragonsend UP.BIN" || fail "dragonsend UP.BIN"

"$DD" remote get ALL.BIN "$run/all2.bin" > /dev/null && cmp -s "$run/all.bin" "$run/all2.bin" \
    && ok "get con los 256 valores" || fail "get ALL.BIN"
for n in ${SIZES:-0 1 255 256 257 771 5000 20000}; do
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
"$DD" remote put "$run/all.bin" A2.BIN -o > /dev/null && "$DD" remote get A2.BIN "$run/a2.bin" > /dev/null \
    && cmp -s "$run/all.bin" "$run/a2.bin" && ok "put con los 256 valores" || fail "put con los 256 valores"
"$DD" remote put "$run/f1.bin" F1.DAT > /dev/null 2>&1 && fail "sobrescribe sin -o" || ok "no sobrescribe sin -o"
"$DD" remote get NOESTA.DAT "$run/x" > /dev/null 2>&1 && fail "get de un archivo que no existe" || ok "get de un archivo que no existe"
"$DD" remote screen | grep -q "DRAGONDROP ON OS-9" && ok "pantalla" || fail "pantalla"
"$DD" remote info | grep -q '"connected":true' && ok "sigue conectado" || fail "desconectado al final"
# HOLD=file: keep everything running while the file exists
if [ -n "${HOLD:-}" ]; then touch "$HOLD"; echo "esperando: borra $HOLD"; while [ -f "$HOLD" ]; do sleep 2; done; fi
[ $fails = 0 ] && echo "TODO BIEN" || echo "$fails FALLOS (registros en $run)"
exit $fails
