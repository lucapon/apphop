import SwiftUI

struct UpdatesSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var updates = UpdateChecker.shared
    @AppStorage(Preferences.Key.checkForUpdates) private var checkForUpdates = true

    private var status: String {
        switch updates.state {
        case .idle: "Version \(UpdateChecker.currentVersion)"
        case .checking: "Checking for updates…"
        case .upToDate: "AppHop \(UpdateChecker.currentVersion) is up to date"
        case .available(let release): "AppHop \(release.version) is available"
        case .failed: "Couldn't check for updates"
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack {
                        if updates.availableRelease != nil {
                            Button("Download…", action: updates.download)
                        }
                        Button("Check Now") { Task { await updates.check() } }
                            .disabled(updates.state == .checking)
                    }
                } label: {
                    Text(status)
                    if let lastCheck = updates.lastCheck {
                        Text("Last checked \(lastCheck.formatted(.relative(presentation: .named)))")
                    }
                }
                Toggle("Check for updates automatically", isOn: $checkForUpdates)
                    .onChange(of: checkForUpdates) { _, enabled in
                        if enabled { updates.checkIfDue() }
                    }
            } footer: {
                Footnote("AppHop asks GitHub once a day if there's a new version. Nothing else is sent. New versions are downloaded from the release page and replace the app in your Applications folder.")
            }
        }
        .settingsPage(model)
    }
}
