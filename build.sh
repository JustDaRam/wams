#!/bin/zsh
# Builds Wams.app for this Mac, and Wams.dmg to give to others.
set -e
cd "${0:A:h}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Wams.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$work/t.iconset"
# The app for Apple and Intel Macs, and a copy with the checks built in, side by side. The checks never ship.
for cpu in arm64 x86_64; do swiftc -O -wmo -swift-version 5 -target $cpu-apple-macos14.4 -Xlinker -dead_strip Sources/*.swift -o "$work/$cpu" & done
swiftc -O -wmo -D CHECKS -swift-version 5 -target "$(uname -m)-apple-macos14.4" Sources/*.swift -o "$work/checks" & wait
lipo -create "$work/arm64" "$work/x86_64" -output "$app/MacOS/Wams"
strip -x "$app/MacOS/Wams" 2>/dev/null
cp Info.plist "$app/Info.plist"
mkdir -p test-output
# Four independent parts, side by side.
pids=(); for n in 1 2 3 4; do "$work/checks" --test test-output $n > "$work/part$n" 2>&1 & pids+=(${!}); done
bad=0; for n in 1 2 3 4; do wait ${pids[$n]} || bad=1; done
sort -u "$work"/part? | tee test-output/checks.txt | grep -v '^PASS' || true
echo "$(grep -c '^PASS' test-output/checks.txt) checks passed"
[[ $bad == 0 ]] || { echo "Some checks failed; the app was left as it was."; exit 1; }
for s in 16 32 128 256 512; do
  sips -z $s $s test-output/icon.png --out "$work/t.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) test-output/icon.png --out "$work/t.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$work/t.iconset" -o "$app/Resources/Wams.icns"
# "Wams Updates" is this app's own key. It names no one, lets macOS remember permissions from one version to the next,
# and is how Wams knows an update is genuine. Without it the shared copy is unsigned and can't update itself.
key=$(security find-identity -p codesigning | awk '/"Wams Updates"/ {print $2; exit}')
mkdir "$work/dmg"; cp -R "$work/Wams.app" "Read me first.txt" "$work/dmg/"; ln -s /Applications "$work/dmg/Applications"
[[ -z "$key" || -z "$(plutil -extract WamsUpdates raw Info.plist 2>/dev/null)" ]] || echo "Wams updates itself, so you only need to do this once." >> "$work/dmg/Read me first.txt"
codesign --force --timestamp=none --sign "${key:--}" "$work/dmg/Wams.app"
codesign --verify --strict "$work/dmg/Wams.app"
hdiutil create -quiet -volname Wams -srcfolder "$work/dmg" -format ULFO -ov "$work/Wams.dmg"
rm -f Wams.zip
[[ -z "$key" ]] || ditto -c -k --keepParent "$work/dmg/Wams.app" Wams.zip       # what installed copies download
# This Mac's copy: the same key, or else the Apple Development certificate, so macOS remembers its permissions between builds.
who=${key:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}
[[ -n "$who" ]] || echo "No signing certificate found: macOS will ask for permission again."
codesign --force --timestamp=none --sign "${who:--}" "$work/Wams.app"
codesign --verify --strict "$work/Wams.app"
rm -rf Wams.app
mv "$work/Wams.app" .
mv -f "$work/Wams.dmg" .
echo "Built Wams.app and Wams.dmg"
