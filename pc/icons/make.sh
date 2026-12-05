#!/bin/bash
# Tray and app icons from the Dragon Data dragon (needs ImageMagick).
# Source: plugin/dragondrop/dragon.png, white on transparent.
#   wait = white dragon (no Dragon connected), with a dark edge for light bars
#   conn = red dragon (a Dragon is connected)
#   send = red dragon with a white dot (file in transit)
#   off  = grey dragon
set -euo pipefail
cd "$(dirname "$0")"
src=../../plugin/dragondrop/dragon.png
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
red='#DC1018'
# the dragon fitted into a 256x256 square, white on transparent
magick "$src" -channel RGB -evaluate set 100% +channel -resize 240x240 \
  -background none -gravity center -extent 256x256 "$tmp/white.png"
tint() { magick "$tmp/white.png" -channel RGB -fill "$1" -colorize 100 +channel "$2"; }
magick "$tmp/white.png" -channel A -morphology Dilate Disk:7 +channel \
  -channel RGB -fill '#202020' -colorize 100 +channel -channel A -evaluate multiply 0.8 +channel "$tmp/edge.png"
magick "$tmp/edge.png" "$tmp/white.png" -composite "$tmp/wait.png"
tint "$red" "$tmp/conn.png"
tint '#8A8A8A' "$tmp/off.png"
magick "$tmp/conn.png" -fill white -stroke '#202020' -strokewidth 10 -draw "circle 212,212 212,250" "$tmp/send.png"
for s in wait off conn send; do
  magick "$tmp/$s.png" -define icon:auto-resize=64,48,40,32,24,20,16 "$s.ico"
  magick "$tmp/$s.png" -resize 64x64 "$s.png"   # Linux and FreeBSD (StatusNotifierItem)
done
magick "$tmp/conn.png" -define icon:auto-resize=256,128,64,48,32,24,16 app.ico
cp "$tmp/conn.png" app.png
# macOS menu bar: template images (black + alpha; macOS paints them for light
# or dark bars), 2x for a 22 pt bar. A dot on the right shows the state.
magick "$src" -resize x34 -channel RGB -evaluate set 0 +channel "$tmp/mtext.png"
w=$(magick identify -format %w "$tmp/mtext.png")
magick "$tmp/mtext.png" -background none -gravity west -extent $((w + 16))x40 mac-wait.png
magick mac-wait.png -fill black -draw "circle $((w + 9)),33 $((w + 9)),27" mac-conn.png
magick mac-wait.png -fill none -stroke black -strokewidth 2.5 -draw "circle $((w + 9)),33 $((w + 9)),28" mac-send.png
magick mac-wait.png -channel A -evaluate multiply 0.45 +channel mac-off.png
