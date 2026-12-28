#!/bin/zsh
# Publishes a new version of Wams: ./release.sh 0.3 "What is new"
set -e
cd "${0:A:h}"
v=$1 new=$2
[[ "$v" =~ '^[0-9]+(\.[0-9]+)+$' && -n "$new" ]] || { echo 'Use it like this: ./release.sh 0.3 "What is new"'; exit 1; }
repo=$(plutil -extract WamsUpdates raw Info.plist 2>/dev/null) || { echo "Info.plist doesn't name the GitHub repo yet (WamsUpdates)."; exit 1; }
security find-identity -p codesigning | grep -q '"Wams Updates"' || { echo 'The "Wams Updates" key is missing from this Mac, so installed copies would refuse this version.'; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Sign in to GitHub first: gh auth login"; exit 1; }
! gh release view "v$v" --repo "$repo" >/dev/null 2>&1 || { echo "Version $v is already out. Pick a higher number."; exit 1; }
plutil -replace CFBundleShortVersionString -string "$v" Info.plist
plutil -replace CFBundleVersion -string "$(( $(plutil -extract CFBundleVersion raw Info.plist) + 1 ))" Info.plist
./build.sh
git add -A
git commit -qm "Wams $v: $new" ${WAMS_NOTE:+-m "$WAMS_NOTE"}
git push -q origin HEAD
gh release create "v$v" Wams.dmg Wams.zip --repo "$repo" --title "Wams $v" --notes "$new"
echo "Wams $v is out. Installed copies pick it up within half a day, or at once with Check now."
