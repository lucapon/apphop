# Contributing to AppHop

Bug reports, ideas and pull requests are welcome. For larger changes, please open an issue first so we can agree on the approach.

## Building

You need macOS 14 or later and Xcode or the Command Line Tools (Swift 5.10+).

```sh
./build.sh                # builds build/AppHop.app for this Mac
UNIVERSAL=1 ./build.sh    # builds it for both Apple silicon and Intel
./build.sh install        # copies it to ~/Applications and launches it
```

The app is signed ad hoc with a designated requirement tied to its bundle identifier (`com.roddlab.apphop`), so the Accessibility and Screen Recording permissions keep working after a rebuild. If you granted them to an earlier build and they don't work, reset them with `tccutil reset Accessibility com.roddlab.apphop` and `tccutil reset ScreenCapture com.roddlab.apphop`, then grant them again. You can also sign with your own certificate: `CODESIGN_IDENTITY="Certificate name" ./build.sh install`.

## Project layout

- `Sources/AppHop`: the app (AppKit menu bar app with SwiftUI settings). `PrivateAPI.swift` wraps the undocumented macOS APIs used for windows on other Spaces.
- `Resources`: `Info.plist`, the app icon and the disk image background
- `scripts/make-icon.swift`: draws the app icon. Regenerate `Resources/AppIcon.icns` with `swift scripts/make-icon.swift`. The menu bar icon in `Sources/AppHop/CardsIcon.swift` uses the same shape, so keep the two in sync.
- `scripts/make-dmg.sh`: packages the app into the disk image published with each release, for example `scripts/make-dmg.sh build/AppHop.app AppHop.dmg`. Its background is drawn by `scripts/make-dmg-background.swift`.
- `scripts/make-appcast.sh`: writes the [Sparkle](https://sparkle-project.org) feed that installed copies read to find and verify new versions.

## Pull requests

- Keep each pull request focused on one change.
- Build the app and check your change by hand before opening it, ideally with windows on more than one Space.
- Don't bump the version or edit `CHANGELOG.md`: that's done when a release is published.
- By contributing, you agree that your code is released under the [GPL v3 or later](LICENSE), like the rest of the project.
