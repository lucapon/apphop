#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

SWIFT_FLAGS=(-c release)
if [[ -n "${UNIVERSAL:-}" ]]; then
    SWIFT_FLAGS+=(--arch arm64 --arch x86_64)
fi
swift build "${SWIFT_FLAGS[@]}"
BIN="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/AppHop"

APP="build/AppHop.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AppHop"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Sparkle compares CFBundleVersion to decide whether an update is newer.
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $VERSION" "$APP/Contents/Info.plist"

mkdir -p "$APP/Contents/Frameworks"
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/AppHop"
cp "$(find .build/artifacts -path "*/Sparkle/LICENSE" | head -1)" "$APP/Contents/Resources/Sparkle-LICENSE.txt"

BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" Resources/Info.plist)
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    codesign --force --sign "$CODESIGN_IDENTITY" "$APP"
else
    # With ad hoc signing the default requirement is the cdhash, which changes on every build
    # and drops the Accessibility permission: tie it to the bundle identifier instead.
    codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
fi

if [[ "${1:-}" == "install" ]]; then
    pkill -x AppHop || true
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/AppHop.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/AppHop.app"
    echo "Installed to ~/Applications/AppHop.app"
else
    echo "Built $APP"
fi
