import AppKit

MainActor.assumeIsolated {
    Preferences.registerDefaults()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
