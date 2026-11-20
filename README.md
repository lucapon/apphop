# AppHop

A keyboard-driven window switcher for the macOS menu bar. Hold **⌥** and press **⇥** to see every open window, with a live preview, then release **⌥** to jump straight to the one you picked, even on another desktop.

## Features

- **Window previews or app icons**, in three sizes
- **Windows from all Spaces**, marked with the number of their desktop, or from the current Space only
- **Minimized windows and hidden apps** can be shown or left out. Minimized windows come after the others
- **One window per app** or all of them
- **Excluded apps** that never appear in the switcher
- **App shortcuts**: a shortcut for each app brings its last used window to the front, and pressing it again goes through its other windows. Apps that aren't open are left closed
- **Customizable shortcuts**: hold ⌥, ⌘ or ⌃ and press any key, and add as many shortcuts as you like. With ⌘⇥ AppHop replaces the system app switcher, which is turned back on when AppHop quits

## Usage

| Key | Action |
| --- | --- |
| ⌥⇥ | Open the switcher (customizable). Press ⇥ again to move to the next window |
| ⇧ | Go back, together with ⇥ |
| ← → ↑ ↓ | Move through windows |
| Release ⌥, ↩ or Space | Switch to the selected window |
| 1 … 9 | Switch to the window with that number |
| W | Close the window, and quit the app if it was its last one |
| M | Minimize or restore the window |
| H | Hide or show the app |
| Q | Quit the app |
| esc | Close the switcher |

You can also pick a window with the mouse. A quick ⌥⇥ without pausing switches to the previous window without showing the switcher.

## Settings

Open them from the menu bar icon → **Settings…** (⌘,), or by launching the app again while it's running.

- **General**: launch at login, shortcuts, permissions
- **App Shortcuts**: a shortcut for each app
- **Appearance**: window previews or app icons, size
- **Windows**: all Spaces or current Space, minimized windows, hidden apps, one window per app, excluded apps

## Permissions

- **Accessibility**: required, to see the shortcut and to list, focus and manage windows.
- **Screen Recording**: only for window previews. Without it, app icons are shown instead. Previews are kept in memory and never leave your Mac.

AppHop makes no network connections.

## How it works

The accessibility API only lists the windows on the current Space, so AppHop also uses undocumented macOS APIs (the same approach as other window switchers) to find windows on other Spaces, to know which Space they're on and to bring them to the front. These APIs may change in future macOS versions.

## Build

Requires macOS 14 or later and the Xcode command line tools.

```sh
./build.sh           # builds build/AppHop.app
./build.sh install   # builds, copies to ~/Applications and opens it
UNIVERSAL=1 ./build.sh   # arm64 + x86_64
swift scripts/make-icon.swift   # regenerates the app icon
```

The app is signed ad hoc with a requirement tied to the bundle identifier, so the permissions survive rebuilds. Set `CODESIGN_IDENTITY` to sign with a certificate instead.

## License

GPL-3.0, see [LICENSE](LICENSE).
