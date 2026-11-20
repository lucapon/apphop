import SwiftUI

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
                KeyRow(keys: "1 … 9", action: "Switch to the window with that number")
                KeyRow(keys: "W", action: "Close the window, and quit the app if it was its last one")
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
