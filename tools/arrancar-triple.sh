#!/bin/sh
set -eu
bundle=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
video=${1:-native}
if [ "$#" -gt 0 ]; then shift; fi
cart=triple-ide
case "$video" in
    native) ;;
    wordpak|pbj|wordpak2p|supersprite|supersprite-mpi) cart="triple-$video" ;;
    *) echo "Uso: $0 [native|wordpak|pbj|wordpak2p|supersprite|supersprite-mpi]" >&2; exit 2 ;;
esac
exec "${XROAR:-xroar}" -c "$bundle/triple.conf" -m dragon64 -cart "$cart" \
    -rompath "$bundle:${XROAR_ROM_PATH:-$HOME/.local/share/xroar/roms}" \
    -load-hd0 "$bundle/dragon64-triple.img" "$@"
