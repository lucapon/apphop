import AppKit
import Carbon
import Combine
import ServiceManagement
import SwiftUI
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

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appShortcuts, appearance, windows

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appShortcuts: "App Shortcuts"
        case .appearance: "Appearance"
        case .windows: "Windows"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appShortcuts: "command"
        case .appearance: "paintbrush"
        case .windows: "macwindow.on.rectangle"
        }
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

private extension View {
    func settingsPage(_ model: SettingsModel) -> some View {
        formStyle(.grouped)
            .onAppear(perform: model.reload)
    }
}

private struct Footnote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let grant: () -> Void

    var body: some View {
        LabeledContent {
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Grant…", action: grant)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $model.pane) { pane in
                Label {
                    Text(pane.title)
                } icon: {
                    Image(systemName: pane.symbol)
                }
                .listItemTint(.fixed(.primary))
            }
            .navigationSplitViewColumnWidth(180)
            .toolbar(removing: .sidebarToggle)
            .safeAreaInset(edge: .bottom) { VersionView() }
        } detail: {
            let pane = model.pane ?? .general
            Group {
                switch pane {
                case .general: GeneralSettingsView(model: model)
                case .appShortcuts: AppShortcutsSettingsView(model: model)
                case .appearance: AppearanceSettingsView(model: model)
                case .windows: WindowSettingsView(model: model)
                }
            }
            .navigationTitle(pane.title)
        }
        .frame(width: 700, height: 600)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var recordingRow: some View {
        HStack {
            Label("Hold ⌥, ⌘ or ⌃ and press a key", systemImage: "keyboard")
                .foregroundStyle(Color.accentColor)
            Spacer()
            Button("Cancel", action: model.cancelRecording)
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Open AppHop at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
            }

            Section {
                if model.shortcuts.isEmpty, !model.isRecording {
                    Text("No shortcuts: the switcher can't be opened")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(model.shortcuts.enumerated()), id: \.offset) { index, shortcut in
                    if model.recordingIndex == index {
                        recordingRow
                    } else {
                        HStack {
                            KeyCaps(keys: shortcut.keys)
                            Spacer()
                            IconButton(symbol: "square.and.pencil", help: "Change shortcut") {
                                model.changeShortcut(at: index)
                            }
                            .disabled(model.isRecording || !model.accessibility)
                            IconButton(symbol: "trash", help: "Remove shortcut") {
                                model.removeShortcut(at: index)
                            }
                            .disabled(model.isRecording)
                        }
                    }
                }
                if model.recordingIndex == model.shortcuts.count {
                    recordingRow
                }
                HStack {
                    Button("Add Shortcut…", action: model.addShortcut)
                        .disabled(model.isRecording || !model.accessibility)
                    Spacer()
                    if model.shortcuts != SwitchShortcut.defaultList {
                        Button("Restore Default", action: model.resetShortcuts)
                            .disabled(model.isRecording)
                    }
                }
                Toggle(isOn: Binding(get: { model.replacesSystemSwitcher }, set: model.setReplacesSystemSwitcher)) {
                    Text("Replace the macOS app switcher")
                    Text("Adds ⌘⇥ as a shortcut. The macOS ⌘⇥ is turned off while AppHop is running and turned back on when it quits.")
                }
                .disabled(model.isRecording)
            } header: {
                Text("Shortcuts")
            } footer: {
                if let error = model.shortcutError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
                PermissionRow(
                    title: "Accessibility",
                    detail: "Needed to see the shortcut and to list, focus and manage windows.",
                    granted: model.accessibility
                ) {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                PermissionRow(
                    title: "Screen Recording",
                    detail: "Needed only for window previews. Images never leave your Mac.",
                    granted: model.screenRecording
                ) {
                    Permissions.requestScreenRecording()
                    Permissions.openScreenRecordingSettings()
                }
            } header: {
                Text("Permissions")
            } footer: {
                Footnote("After granting Screen Recording, macOS may ask you to quit and reopen AppHop.")
            }

            Section {
                KeyRow(keys: "→  ←  ↑  ↓", action: "Move the selection")
                KeyRow(keys: "↩  or  Space", action: "Switch to the selected window")
                KeyRow(keys: "W", action: "Close the window")
                KeyRow(keys: "M", action: "Minimize or restore the window")
                KeyRow(keys: "H", action: "Hide or show the app")
                KeyRow(keys: "Q", action: "Quit the app")
                KeyRow(keys: "⎋", action: "Close the switcher")
            } header: {
                Text("Keys in the Switcher")
            } footer: {
                Footnote("While you keep holding the modifier of a shortcut, press its key again to go to the next window, add ⇧ to go back, and release the modifier to switch.")
            }
        }
        .settingsPage(model)
        .onDisappear {
            if model.isRecording { model.cancelRecording() }
        }
        .onReceive(refresh) { _ in model.reload() }
        .alert(
            "Couldn't change the login item",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
            presenting: model.errorMessage
        ) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct AppShortcutsSettingsView: View {
    @ObservedObject var model: SettingsModel

    private var newAppBeingRecorded: String? {
        guard let bundleID = model.recordingApp, !model.appShortcuts.contains(where: { $0.bundleID == bundleID }) else { return nil }
        return bundleID
    }

    var body: some View {
        Form {
            Section {
                if model.appShortcuts.isEmpty, newAppBeingRecorded == nil {
                    Text("No app shortcuts")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.appShortcuts, id: \.bundleID) { shortcut in
                    row(for: AppInfo(bundleID: shortcut.bundleID), shortcut: shortcut)
                }
                if let bundleID = newAppBeingRecorded {
                    row(for: AppInfo(bundleID: bundleID), shortcut: nil)
                }
                Menu("Add App…") {
                    ForEach(model.runningAppsWithoutShortcut) { app in
                        Button {
                            model.recordAppShortcut(for: app.bundleID)
                        } label: {
                            Label {
                                Text(app.name)
                            } icon: {
                                AppIconView(icon: app.icon)
                            }
                        }
                    }
                    Divider()
                    Button("Other App…", action: model.chooseAppForShortcut)
                }
                .fixedSize()
                .disabled(model.isRecording || !model.accessibility)
            } header: {
                Text("App Shortcuts")
            } footer: {
                if let error = model.appShortcutError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Footnote("Press the shortcut of an app to bring its last used window to the front, press it again to go through its other windows. If the app isn't open, it's launched.")
                }
            }
        }
        .settingsPage(model)
        .onDisappear {
            if model.isRecording { model.cancelRecording() }
        }
    }

    private func row(for app: AppInfo, shortcut: AppShortcut?) -> some View {
        HStack {
            AppIconView(icon: app.icon)
            Text(app.name)
            Spacer()
            if model.recordingApp == app.bundleID {
                Text("Press a shortcut…")
                    .foregroundStyle(Color.accentColor)
                Button("Cancel", action: model.cancelRecording)
            } else if let shortcut {
                KeyCaps(keys: shortcut.keys)
                IconButton(symbol: "square.and.pencil", help: "Change shortcut") {
                    model.recordAppShortcut(for: app.bundleID)
                }
                .disabled(model.isRecording || !model.accessibility)
                IconButton(symbol: "trash", help: "Remove shortcut") {
                    model.removeAppShortcut(for: app.bundleID)
                }
                .disabled(model.isRecording)
            }
        }
    }
}

private struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .frame(minWidth: 16)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.tertiary, lineWidth: 0.5))
            }
        }
    }
}

private struct KeyRow: View {
    let keys: String
    let action: String

    var body: some View {
        LabeledContent(action) {
            Text(keys)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

struct AppearanceSettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(Preferences.Key.style) private var style = SwitcherStyle.thumbnails
    @AppStorage(Preferences.Key.size) private var size = SwitcherSize.medium

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Picker("Show", selection: $style) {
                    ForEach(SwitcherStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                Picker("Size", selection: $size) {
                    ForEach(SwitcherSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                if style == .thumbnails, !model.screenRecording {
                    HStack {
                        Footnote("Previews need the Screen Recording permission: until then, app icons are shown.")
                        Button("Grant…") {
                            Permissions.requestScreenRecording()
                            Permissions.openScreenRecordingSettings()
                        }
                        .controlSize(.small)
                    }
                } else {
                    Footnote(style == .thumbnails
                        ? "Each window is shown with a live preview, its app icon and its title."
                        : "Each window is shown with its app icon. The selected window's title appears below.")
                }
            }
        }
        .settingsPage(model)
        .onReceive(refresh) { _ in model.reload() }
    }
}

struct WindowSettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(Preferences.Key.windowScope) private var scope = WindowScope.allSpaces
    @AppStorage(Preferences.Key.showMinimized) private var showMinimized = true
    @AppStorage(Preferences.Key.showHidden) private var showHidden = true
    @AppStorage(Preferences.Key.onePerApp) private var onePerApp = false

    var body: some View {
        Form {
            Section {
                Picker("Show windows from", selection: $scope) {
                    ForEach(WindowScope.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show minimized windows", isOn: $showMinimized)
                Toggle("Show windows of hidden apps", isOn: $showHidden)
                Picker("For each app", selection: $onePerApp) {
                    Text("Show all its windows").tag(false)
                    Text("Show only its most recent window").tag(true)
                }
            } footer: {
                Footnote("Windows on another desktop are marked with its number, minimized windows with – and windows of hidden apps with a crossed-out eye.")
            }

            Section {
                if model.excludedApps.isEmpty {
                    Text("No excluded apps")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.excludedApps) { app in
                    HStack {
                        AppIconView(icon: app.icon)
                        Text(app.name)
                        Spacer()
                        Button {
                            model.include(app.bundleID)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove from excluded apps")
                    }
                }
                Menu("Add App…") {
                    ForEach(model.runningAppsToExclude) { app in
                        Button {
                            model.exclude([app.bundleID])
                        } label: {
                            Label {
                                Text(app.name)
                            } icon: {
                                AppIconView(icon: app.icon)
                            }
                        }
                    }
                    Divider()
                    Button("Other App…", action: model.chooseAppsToExclude)
                }
                .fixedSize()
            } header: {
                Text("Excluded Apps")
            } footer: {
                Footnote("The windows of these apps never appear in the switcher.")
            }
        }
        .settingsPage(model)
    }
}

private struct VersionView: View {
    private var version: String {
        "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")"
    }

    var body: some View {
        Text(version)
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
    }
}

private struct AppIconView: View {
    let icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: Self.small(icon))
            } else {
                Image(systemName: "app.dashed")
            }
        }
        .frame(width: 18, height: 18)
    }

    private static func small(_ icon: NSImage) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        return NSImage(size: size, flipped: false) { rect in
            icon.draw(in: rect)
            return true
        }
    }
}

@MainActor
final class SettingsWindowController {
    static let windowIdentifier = NSUserInterfaceItemIdentifier("settings")

    private var window: NSWindow?
    private let makeModel: () -> SettingsModel

    init(makeModel: @escaping () -> SettingsModel) {
        self.makeModel = makeModel
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: makeModel())))
            window.title = "AppHop Settings"
            window.identifier = Self.windowIdentifier
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // An accessory app isn't brought to the front by the cooperative activation of NSApp.activate().
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}
