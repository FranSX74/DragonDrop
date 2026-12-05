#!/bin/bash
# Build dragondrop (Go). With no arguments: this machine, in pc/dist/dragondrop.
# With "all": every target in pc/dist/dragondrop-OS-ARCH[.exe].
set -euo pipefail
cd "$(dirname "$0")"
flags=(-trimpath -ldflags "-s -w")
if [[ ${1:-} != all ]]; then
  CGO_ENABLED=0 go build "${flags[@]}" -o dist/dragondrop .
  exit
fi
for t in linux/amd64 linux/arm64 freebsd/amd64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64; do
  os=${t%/*} arch=${t#*/} ext=
  [[ $os == windows ]] && ext=.exe
  CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build "${flags[@]}" -o "dist/dragondrop-$os-$arch$ext" .
  echo "dist/dragondrop-$os-$arch$ext"
  if [[ $os == windows ]]; then  # the tray program: no console window
    CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build -trimpath -ldflags "-s -w -H windowsgui -X main.defaultCmd=tray" \
      -o "dist/DragonRemote-$os-$arch.exe" .
    echo "dist/DragonRemote-$os-$arch.exe"
    # the download for Windows users: both programs and a short guide
    v=$(grep -oP 'Version\s+= "\K[^"]+' util.go)
    z=$(mktemp -d)
    cp "dist/DragonRemote-$os-$arch.exe" "$z/DragonRemote.exe"
    cp "dist/dragondrop-$os-$arch.exe" "$z/dragondrop.exe"
    cp windows/LEEME.txt "$z/"
    rm -f "dist/DragonRemote-$v-$os-$arch.zip"
    (cd "$z" && zip -q -9 "$OLDPWD/dist/DragonRemote-$v-$os-$arch.zip" DragonRemote.exe dragondrop.exe LEEME.txt)
    rm -rf "$z"
    echo "dist/DragonRemote-$v-$os-$arch.zip"
  fi
done
