import SwiftUI
import UniformTypeIdentifiers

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
