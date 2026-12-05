#!/bin/bash
# DragonR for NitrOS-9 in XRoar: the PC types into a shell on the
# Dragon, reads the virtual screen, and moves files.
#   test/os9r-test.sh
set -u
cd "$(dirname "$0")/.."
XROAR=${XROAR:-$HOME/Work/XRoar_Ferpect/build/src/xroar}
DD=${DRAGONDROP:-$PWD/pc/dist/dragondrop}
OS9DSK=${OS9DSK:-$HOME/Work/nitros9/recipes/d64/floppy/l1_d64_hr_40d.dsk}
run=$(mktemp -d /tmp/ddr.XXXX)
export XDG_RUNTIME_DIR=$run XDG_CONFIG_HOME=$run/cfg
fails=0
ok()   { echo "OK    $*"; }
fail() { echo "FALLO $*"; fails=$((fails + 1)); }

os9/build.sh > /dev/null || exit 99
PORT=${PORT:-16807}
d=$run/t.${OS9DSK##*.}
cp "$OS9DSK" "$d"
os9 copy -r build/dragonr "$d,CMDS/dragonr" && os9 attr -e -pe "$d,CMDS/dragonr" > /dev/null
case $OS9DSK in   # .img: the IDE hard disk of tools/mkcommon.sh
*.img) dev=/dd; media=(-cart-type ide -cart-rom "${HDBROM:-build/hdbdos-common.rom}" -load-hd0 "$d"); boot=' DOS\r' ;;
*)     dev=/d0; media=(-cart dragondos -load-fd0 "$d"); boot=' BOOT\r' ;;
esac
printf "${OS9PRE:-}"'chd '$dev'\rdragonr 127.0.0.1:%s\r' $((PORT + 2)) > "$run/startup"
os9 del "$d,startup"; os9 copy -r "$run/startup" "$d,startup"

setsid "$DD" serve --port $PORT --bind 127.0.0.1 --no-ap --no-announce -v > "$run/server.log" 2>&1 &
srv=$!
xr=
trap 'kill $xr $srv 2>/dev/null; wait 2>/dev/null' EXIT
setsid "$XROAR" -m dragon64 -ui ${XUI:-null} -ao null "${media[@]}" \
    -type "$boot" > "$run/xroar.log" 2>&1 &
xr=$!
for _ in $(seq 120); do
    "$DD" remote info 2>/dev/null | grep -q '"connected":true' && break
    sleep 0.5
done
"$DD" remote info | grep -q '"connected":true' && ok "conecta" || { fail "no conecta"; cat "$run/server.log"; exit 1; }
# wait for the prompt
for _ in $(seq 20); do "$DD" remote screen | grep -q "OS9:" && break; sleep 0.5; done
"$DD" remote screen | grep -q "OS9:" && ok "indicador del shell" || fail "sin indicador del shell"

"$DD" remote type 'dir\n' > /dev/null
for _ in $(seq 30); do "$DD" remote screen | grep -q "startup" && break; sleep 0.5; done
"$DD" remote screen | grep -q "startup" && ok "dir" || { fail "dir"; "$DD" remote screen; }

"$DD" remote type 'echo HOLAX\bA\n' > /dev/null
for _ in $(seq 20); do "$DD" remote screen | grep -q "^HOLAA" && break; sleep 0.5; done
"$DD" remote screen | grep -q "^HOLAA" && ok "echo con borrado" || { fail "echo con borrado"; "$DD" remote screen; }

for n in 0 300 5000; do
    head -c $n /dev/urandom > "$run/f$n.bin"
    "$DD" remote put "$run/f$n.bin" "F$n.DAT" -o > /dev/null || fail "put $n"
    "$DD" remote get "F$n.DAT" "$run/b$n.bin" > /dev/null || fail "get $n"
    cmp -s "$run/f$n.bin" "$run/b$n.bin" && ok "$n bytes" || fail "$n bytes distintos"
done
"$DD" remote type 'dir\n' > /dev/null
for _ in $(seq 30); do "$DD" remote screen | grep -q "F5000.DAT" && break; sleep 0.5; done
"$DD" remote screen | grep -q "F5000.DAT" && ok "el shell ve los archivos" || { fail "dir tras put"; "$DD" remote screen; }
[ $fails = 0 ] && echo "TODO BIEN" || echo "$fails FALLOS (registros en $run)"
exit $fails
