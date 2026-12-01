import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = WindowStore()
    private lazy var switcher = SwitcherController(store: store)
    private let tap = KeyboardTap()
    private var statusItem: NSStatusItem?
    private var permissionTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private let updates = UpdateChecker.shared
    private var updateItem: NSMenuItem?
    private var secureInputItem: NSMenuItem?
    private let secureInput = SecureInputMonitor()
    private var secureInputOwner: NSRunningApplication?
    private var updateObserver: AnyCancellable?
    private lazy var settings = SettingsWindowController { [unowned self] in
        SettingsModel(switcher: self.switcher)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        handleTerminationSignals()
        setupStatusItem()
        updates.start()

        switcher.applyShortcut()
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Preferences.shortcuts != self.currentShortcuts else { return }
                self.currentShortcuts = Preferences.shortcuts
                self.switcher.applyShortcut()
            }
        }

        tap.handler = { [unowned self] type, event in self.switcher.handle(type, event) }

        if Permissions.accessibility {
            startSwitching()
        } else {
            Permissions.requestAccessibility()
            settings.show()
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, Permissions.accessibility else { return }
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.startSwitching()
                }
            }
        }
    }

    private lazy var currentShortcuts = Preferences.shortcuts

    private func startSwitching() {
        store.start()
        secureInput.onChange = { [weak self] isEnabled, owner in self?.secureInputChanged(isEnabled, owner: owner) }
        secureInput.start()
        if !tap.start() {
            let alert = NSAlert()
            alert.messageText = "AppHop can't read the keyboard shortcut"
            alert.informativeText = "Check that AppHop is enabled in System Settings → Privacy & Security → Accessibility, then reopen it."
            alert.runModal()
        }
        if Preferences.style == .thumbnails, !Permissions.screenRecording, !Preferences.askedScreenRecording {
            Preferences.askedScreenRecording = true
            Permissions.requestScreenRecording()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        switcher.restoreSymbolicHotKeys()
    }

    /// Quitting with a signal (for example from `pkill`) must still turn the system ⌘⇥ back on.
    private func handleTerminationSignals() {
        for signalNumber in [SIGTERM, SIGINT, SIGHUP] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private static func statusIcon() -> NSImage {
        let bounds = CardsIcon.bounds
        let scale = 16 / bounds.height
        let size = NSSize(width: (bounds.width * scale).rounded(.up), height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let transform = NSAffineTransform()
            transform.translateX(by: size.width / 2 - bounds.midX * scale, yBy: size.height / 2 - bounds.midY * scale)
            transform.scale(by: scale)
            transform.concat()
            CardsIcon.draw(ink: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Self.statusIcon()
        item.button?.image?.accessibilityDescription = "AppHop"

        let menu = NSMenu()
        let secureInputItem = NSMenuItem(title: "", action: #selector(showSecureInputOwner), keyEquivalent: "")
        secureInputItem.target = self
        secureInputItem.isHidden = true
        menu.addItem(secureInputItem)
        self.secureInputItem = secureInputItem
        let updateItem = NSMenuItem(title: "", action: #selector(downloadUpdate), keyEquivalent: "")
        updateItem.target = self
        updateItem.isHidden = true
        menu.addItem(updateItem)
        self.updateItem = updateItem
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let checkItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        checkItem.target = self
        menu.addItem(checkItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit AppHop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
        observeUpdates()
    }

    private func observeUpdates() {
        updateObserver = updates.$state.sink { [weak self] state in
            guard let self, let item = self.updateItem else { return }
            if case .available(let release) = state {
                item.title = "Download AppHop \(release.version)…"
                item.isHidden = false
            } else {
                item.isHidden = true
            }
        }
    }

    private func secureInputChanged(_ isEnabled: Bool, owner: NSRunningApplication?) {
        switcher.isSecureInputEnabled = isEnabled
        secureInputOwner = owner
        statusItem?.button?.appearsDisabled = isEnabled
        guard let item = secureInputItem else { return }
        item.isHidden = !isEnabled
        let name = owner?.localizedName ?? "Another app"
        item.title = "Shortcuts paused by \(name)"
        let explanation = "\(name) is using secure keyboard entry, usually for a password field. Leave the field or quit \(name) to resume."
        if #available(macOS 14.4, *) {
            item.subtitle = explanation
        } else {
            item.toolTip = explanation
        }
        statusItem?.button?.toolTip = isEnabled ? item.title : nil
    }

    @objc private func showSecureInputOwner() {
        secureInputOwner?.activate()
    }

    @objc private func downloadUpdate() {
        updates.download()
    }

    @objc private func checkForUpdates() {
        Task {
            let state = await updates.check()
            let alert = NSAlert()
            switch state {
            case .available(let release):
                alert.messageText = "AppHop \(release.version) is available"
                alert.informativeText = "You have version \(UpdateChecker.currentVersion). Download the new version from GitHub and replace the app in your Applications folder."
                alert.addButton(withTitle: "Download")
                alert.addButton(withTitle: "Later")
            case .upToDate:
                alert.messageText = "AppHop is up to date"
                alert.informativeText = "Version \(UpdateChecker.currentVersion) is the latest version."
            default:
                alert.messageText = "Couldn't check for updates"
                alert.informativeText = "Check your internet connection and try again."
            }
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, case .available = state {
                updates.download()
            }
        }
    }

    @objc private func showSettings() {
        DispatchQueue.main.async { self.settings.show() }
    }
}
