# AppHop

A free, open-source window switcher for macOS. Hold **⌥** and press **⇥** to see every open window with a live preview, across all your Spaces, then release **⌥** to jump straight to the one you picked.

![The AppHop switcher](docs/switcher.png)

## Install

1. Download `AppHop-<version>.dmg` from the [latest release](https://github.com/LucaPon/apphop/releases/latest) and open it.
2. Drag **AppHop** into the Applications folder.
3. Open it. The first time, macOS blocks it because the app isn't notarized by Apple (that requires a paid developer account), and shows a message saying it can't verify the app. Click **Done**, then:
   - open **System Settings → Privacy & Security**, scroll down to the Security section and click **Open Anyway** next to the message about AppHop;
   - confirm with **Open Anyway** and your password.

   Alternatively, remove the quarantine flag from the Terminal and open the app normally:

   ```sh
   xattr -dr com.apple.quarantine /Applications/AppHop.app
   ```

   You only need to do this once.
4. Grant the **Accessibility** permission when asked (System Settings → Privacy & Security → Accessibility). AppHop needs it to see the shortcut and to switch windows. For window previews, also grant **Screen Recording**; without it, app icons are shown instead.

AppHop runs on macOS 14 or later, on both Apple silicon and Intel Macs. It lives in the menu bar and has no Dock icon.

## Features

- **Window previews or app icons**, in three sizes
- **Windows from all Spaces**, marked with the number of their desktop, or from the current Space only
- **Minimized windows and hidden apps** can be shown or left out. Minimized windows come after the others
- **One window per app** or all of them
- **Excluded apps** that never appear in the switcher
- **App shortcuts**: a shortcut for each app brings its last used window to the front, and pressing it again goes through its other windows. Apps that aren't open are left closed
- **Updates**: AppHop tells you when a new version is out, in the menu bar menu and in Settings, and installs it for you
- **Customizable shortcuts**: hold ⌥, ⌘ or ⌃ and press any key, and add as many shortcuts as you like. With ⌘⇥ AppHop replaces the system app switcher, which is turned back on when AppHop quits

## Usage

| Key | Action |
| --- | --- |
| ⌥⇥ | Open the switcher (customizable). Press ⇥ again to move to the next window |
| ⇧ | Go back, together with ⇥ |
| ← → ↑ ↓ | Move through windows |
| Release ⌥, ↩ or Space | Switch to the selected window |
| 1 … 9 | Switch to the window with that number |
| W | Close the window |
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
- **Updates**: check for a new version now, or automatically once a day

## Permissions

- **Accessibility**: required, to see the shortcut and to list, focus and manage windows.
- **Screen Recording**: only for window previews. Without it, app icons are shown instead. Previews are kept in memory and never leave your Mac.

While an app uses secure keyboard entry, usually for a password field, macOS doesn't pass the shortcuts to AppHop. The menu bar icon dims and its menu shows which app is doing it; in the meantime ⌘⇥ opens the macOS app switcher. Some apps forget to turn it off: leaving the field or quitting the app fixes it.

AppHop connects to the internet only for updates: once a day it asks GitHub if there's a new version, and nothing else is sent. When you install one, it's downloaded from GitHub and installed only if its signature matches. You can turn off the daily check in Settings → Updates.

## How it works

The accessibility API only lists the windows on the current Space, so AppHop also uses undocumented macOS APIs (the same approach as other window switchers) to find windows on other Spaces, to know which Space they're on and to bring them to the front. These APIs may change in future macOS versions.

## Build from source

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Copyright (C) 2026 LucaPon

AppHop is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License v3.0](LICENSE) or (at your option) any later version. It is distributed in the hope that it will be useful, but without any warranty.

AppHop installs updates with [Sparkle](https://sparkle-project.org), released under the MIT license.
