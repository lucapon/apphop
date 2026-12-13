import SwiftUI

struct UpdatesSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var updates = UpdateChecker.shared

    private var status: String {
        if updates.isChecking { return "Checking for updates…" }
        if let version = updates.availableVersion { return "AppHop \(version) is available" }
        if updates.lastCheckFailed { return "Couldn't check for updates" }
        if updates.lastCheck != nil { return "AppHop \(UpdateChecker.currentVersion) is up to date" }
        return "Version \(UpdateChecker.currentVersion)"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack {
                        if updates.availableVersion != nil {
                            Button("Install…", action: updates.showUpdate)
                        }
                        Button("Check Now", action: updates.checkInBackground)
                            .disabled(updates.isChecking)
                    }
                } label: {
                    Text(status)
                    if let lastCheck = updates.lastCheck {
                        Text("Last checked \(lastCheck.formatted(.relative(presentation: .named)))")
                    }
                }
                Toggle("Check for updates automatically", isOn: $updates.automaticallyChecks)
            }
        }
        .settingsPage(model)
    }
}
