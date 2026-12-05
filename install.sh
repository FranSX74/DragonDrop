#!/bin/bash
# Install DragonDROP for the current user: the dragondrop service (with the
# web page inside), a systemd user unit, and a DragonRemote entry in the
# applications menu that runs the tray icon (dragondrop tray).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

if command -v go >/dev/null; then
  "$here/pc/build.sh"
elif [[ ! -x $here/pc/dist/dragondrop ]]; then
  echo "Falta Go para compilar. Otra opción: guarda el ejecutable de tu sistema como pc/dist/dragondrop." >&2
  exit 1
fi
mkdir -p ~/.local/bin   # (BSD install has no -D)
install -m755 "$here/pc/dist/dragondrop" ~/.local/bin/dragondrop

if command -v systemctl >/dev/null; then   # Linux; FreeBSD has no systemd
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/dragondrop.service <<UNIT
[Unit]
Description=DragonDROP: files and keyboard for a Dragon 64 over a modem
After=network.target NetworkManager.service

[Service]
ExecStart=%h/.local/bin/dragondrop serve
Restart=on-failure

[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
fi

mkdir -p ~/.local/share/icons/hicolor/256x256/apps ~/.local/share/applications
cp "$here/pc/icons/app.png" ~/.local/share/icons/hicolor/256x256/apps/dragonremote.png
cat > ~/.local/share/applications/dragonremote.desktop <<DESKTOP
[Desktop Entry]
Type=Application
Name=DragonRemote
Comment=DragonDROP: archivos y teclado para el Dragon
Exec=$HOME/.local/bin/dragondrop tray
Icon=dragonremote
Terminal=false
Categories=Network;FileTransfer;
DESKTOP
update-desktop-database ~/.local/share/applications >/dev/null 2>&1 || true
gtk-update-icon-cache -q ~/.local/share/icons/hicolor >/dev/null 2>&1 || true

echo "Hecho. Arranca con 'dragondrop on' o abre DragonRemote desde el menú de aplicaciones."
