import AppKit
import Carbon
import Combine
import ServiceManagement
import UniformTypeIdentifiers

struct AppInfo: Identifiable {
    let bundleID: String
    let name: String
    let icon: NSImage?

    var id: String { bundleID }

    init(bundleID: String) {
        self.bundleID = bundleID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = bundleID
            icon = nil
        }
    }

    init(running app: NSRunningApplication) {
        bundleID = app.bundleIdentifier ?? ""
        name = app.localizedName ?? bundleID
        icon = app.icon
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var pane: SettingsPane? = .general
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var accessibility = Permissions.accessibility
    @Published var screenRecording = Permissions.screenRecording
    @Published var errorMessage: String?
    @Published private(set) var excludedApps = Preferences.excludedApps.map(AppInfo.init(bundleID:))
    @Published private(set) var shortcuts = Preferences.shortcuts
    @Published private(set) var appShortcuts = Preferences.appShortcuts
    @Published private(set) var recording: RecordingTarget?
    @Published var shortcutError: String?
    @Published var appShortcutError: String?

    enum RecordingTarget: Equatable {
        /// The index of the shortcut being changed, or `shortcuts.count` when adding a new one.
        case switcher(Int)
        case app(String)
    }

    var isRecording: Bool { recording != nil }

    var recordingIndex: Int? {
        if case .switcher(let index) = recording { index } else { nil }
    }

    var recordingApp: String? {
        if case .app(let bundleID) = recording { bundleID } else { nil }
    }

    private let switcher: SwitcherController

    init(switcher: SwitcherController) {
        self.switcher = switcher
    }

    func reload() {
        accessibility = Permissions.accessibility
        screenRecording = Permissions.screenRecording
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Shortcut

    func addShortcut() {
        startRecording(.switcher(shortcuts.count))
    }

    func changeShortcut(at index: Int) {
        startRecording(.switcher(index))
    }

    private func startRecording(_ target: RecordingTarget) {
        guard !isRecording else { return }
        shortcutError = nil
        appShortcutError = nil
        recording = target
        switcher.startRecording { [weak self] keyCode, flags in
            guard let self else { return }
            switch self.recording {
            case .switcher(let index): self.record(keyCode: keyCode, flags: flags, at: index)
            case .app(let bundleID): self.recordAppShortcut(keyCode: keyCode, flags: flags, for: bundleID)
            case nil: break
            }
        }
    }

    func cancelRecording() {
        switcher.stopRecording()
        recording = nil
    }

    func resetShortcuts() {
        apply(SwitchShortcut.defaultList)
    }

    var replacesSystemSwitcher: Bool {
        shortcuts.contains(.systemSwitcher)
    }

    func setReplacesSystemSwitcher(_ enabled: Bool) {
        guard enabled != replacesSystemSwitcher else { return }
        apply(enabled ? shortcuts + [.systemSwitcher] : shortcuts.filter { $0 != .systemSwitcher })
    }

    func removeShortcut(at index: Int) {
        guard shortcuts.indices.contains(index) else { return }
        var newShortcuts = shortcuts
        newShortcuts.remove(at: index)
        apply(newShortcuts)
    }

    private func record(keyCode: Int, flags: CGEventFlags, at index: Int) {
        let modifiers = HoldModifier.allCases.filter { flags.contains($0.flag) }
        if modifiers.isEmpty, keyCode == kVK_Escape {
            cancelRecording()
            return
        }
        guard modifiers.count == 1, let modifier = modifiers.first else {
            shortcutError = "Hold just one of ⌥, ⌘ or ⌃ while you press the key."
            return
        }
        let shortcut = SwitchShortcut(modifier: modifier, keyCode: keyCode)
        if let existing = shortcuts.firstIndex(of: shortcut), existing != index {
            shortcutError = "\(shortcut.displayString) is already a shortcut. Press a different one."
            return
        }
        if let appShortcut = appShortcuts.first(where: { $0.conflicts(with: shortcut) }) {
            shortcutError = "\(appShortcut.displayString) already opens \(AppInfo(bundleID: appShortcut.bundleID).name). Press a different one."
            return
        }
        cancelRecording()
        var newShortcuts = shortcuts
        if shortcuts.indices.contains(index) {
            newShortcuts[index] = shortcut
        } else {
            newShortcuts.append(shortcut)
        }
        apply(newShortcuts)
    }

    private func apply(_ newShortcuts: [SwitchShortcut]) {
        Preferences.shortcuts = newShortcuts
        shortcuts = newShortcuts
        shortcutError = nil
        switcher.applyShortcut()
    }

    // MARK: App shortcuts

    var runningAppsWithoutShortcut: [AppInfo] {
        let assigned = Set(appShortcuts.map(\.bundleID))
        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return false }
                return id != Bundle.main.bundleIdentifier && !assigned.contains(id)
            }
            .map(AppInfo.init(running:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func recordAppShortcut(for bundleID: String) {
        startRecording(.app(bundleID))
    }

    func chooseAppForShortcut() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Choose"
        panel.message = "Choose the app to open with a shortcut"
        if panel.runModal() == .OK, let bundleID = panel.url.flatMap(Bundle.init(url:))?.bundleIdentifier {
            recordAppShortcut(for: bundleID)
        }
    }

    func removeAppShortcut(for bundleID: String) {
        applyAppShortcuts(appShortcuts.filter { $0.bundleID != bundleID })
    }

    private func recordAppShortcut(keyCode: Int, flags: CGEventFlags, for bundleID: String) {
        let shortcut = AppShortcut(bundleID: bundleID, modifiers: flags, keyCode: keyCode)
        if shortcut.modifiers.isEmpty, keyCode == kVK_Escape {
            cancelRecording()
            return
        }
        guard !shortcut.modifiers.subtracting(.maskShift).isEmpty else {
            appShortcutError = "Hold at least one of ⌘, ⌥ or ⌃ while you press the key."
            return
        }
        if let other = appShortcuts.first(where: { $0.bundleID != bundleID && $0.hasSameKeys(as: shortcut) }) {
            appShortcutError = "\(shortcut.displayString) already opens \(AppInfo(bundleID: other.bundleID).name). Press a different one."
            return
        }
        if shortcuts.contains(where: shortcut.conflicts(with:)) {
            appShortcutError = "\(shortcut.displayString) opens the switcher. Press a different one."
            return
        }
        cancelRecording()
        var newShortcuts = appShortcuts
        if let index = newShortcuts.firstIndex(where: { $0.bundleID == bundleID }) {
            newShortcuts[index] = shortcut
        } else {
            newShortcuts.append(shortcut)
        }
        applyAppShortcuts(newShortcuts)
    }

    private func applyAppShortcuts(_ newShortcuts: [AppShortcut]) {
        Preferences.appShortcuts = newShortcuts
        appShortcuts = newShortcuts
        appShortcutError = nil
        switcher.applyShortcut()
    }

    // MARK: Excluded apps

    var runningAppsToExclude: [AppInfo] {
        let excluded = Set(Preferences.excludedApps)
        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return false }
                return id != Bundle.main.bundleIdentifier && !excluded.contains(id)
            }
            .map(AppInfo.init(running:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func exclude(_ bundleIDs: [String]) {
        var current = Preferences.excludedApps
        for id in bundleIDs where !current.contains(id) {
            current.append(id)
        }
        setExcludedApps(current)
    }

    func include(_ bundleID: String) {
        setExcludedApps(Preferences.excludedApps.filter { $0 != bundleID })
    }

    func chooseAppsToExclude() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Exclude"
        panel.message = "Choose the apps whose windows shouldn't appear in the switcher"
        if panel.runModal() == .OK {
            exclude(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
        }
    }

    private func setExcludedApps(_ bundleIDs: [String]) {
        Preferences.excludedApps = bundleIDs
        excludedApps = bundleIDs.map(AppInfo.init(bundleID:))
    }

    // MARK: Login item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
