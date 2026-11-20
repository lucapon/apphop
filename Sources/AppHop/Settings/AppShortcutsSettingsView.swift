import SwiftUI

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
                    Footnote("Press the shortcut of an app to bring its last used window to the front, press it again to go through its other windows. Apps that aren't open are left closed.")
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
