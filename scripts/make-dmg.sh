#!/bin/bash
# Packages an app into a disk image: scripts/make-dmg.sh build/AppHop.app AppHop-1.0.0.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$1"
OUT="$2"
NAME="AppHop"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/stage/.background"
cp -R "$APP" "$WORK/stage/"
ln -s /Applications "$WORK/stage/Applications"
cp Resources/DmgBackground.tiff "$WORK/stage/.background/background.tiff"

hdiutil create -volname "$NAME" -srcfolder "$WORK/stage" -fs HFS+ -format UDRW "$WORK/rw.dmg" >/dev/null
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$WORK/rw.dmg" | awk '/Apple_HFS/ { print $1 }')

# Finder stores the window layout in the volume's .DS_Store.
osascript <<OSA
tell application "Finder"
    tell disk "$NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {200, 120, 740, 480}
        set options to icon view options of container window
        set arrangement of options to not arranged
        set icon size of options to 112
        set text size of options to 13
        set background picture of options to file ".background:background.tiff"
        set position of item "Applications" of container window to {140, 170}
        set position of item "$(basename "$APP")" of container window to {400, 170}
        update without registering applications
        delay 1
        close
    end tell
end tell
OSA

sync
hdiutil detach "$DEVICE" -quiet
rm -f "$OUT"
hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT" >/dev/null
echo "Created $OUT"
