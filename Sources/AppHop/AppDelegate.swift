import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = WindowStore()
    private lazy var switcher = SwitcherController(store: store)
    private let tap = KeyboardTap()
    private var statusItem: NSStatusItem?
    private var permissionTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private lazy var settings = SettingsWindowController { [unowned self] in
        SettingsModel(switcher: self.switcher)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        handleTerminationSignals()
        setupStatusItem()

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

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "AppHop")
        image?.isTemplate = true
        item.button?.image = image

        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit AppHop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func showSettings() {
        DispatchQueue.main.async { self.settings.show() }
    }
}
