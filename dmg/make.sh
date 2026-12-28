#!/bin/zsh
# Packs a signed Wams.app into a disk image that opens on "drag Wams onto Applications": dmg/make.sh Wams.app Wams.dmg
# "layout" is the .DS_Store Finder saved for a disk named Wams: the window's size, its picture and where the icons sit.
set -e
here=${0:A:h}
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
mkdir -p "$d/Wams/.background"
ditto "$1" "$d/Wams/Wams.app"; ln -s /Applications "$d/Wams/Applications"
cp "$here/background.tiff" "$d/Wams/.background/"; cp "$here/layout" "$d/Wams/.DS_Store"
codesign --verify --strict "$d/Wams/Wams.app"
hdiutil create -quiet -volname Wams -srcfolder "$d/Wams" -format ULFO -ov "$d/Wams.dmg"
mv -f "$d/Wams.dmg" "$2"
