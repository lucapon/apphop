import SwiftUI

struct AppearanceSettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(Preferences.Key.style) private var style = SwitcherStyle.thumbnails
    @AppStorage(Preferences.Key.size) private var size = SwitcherSize.medium
    @AppStorage(Preferences.Key.showNumbers) private var showNumbers = true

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
                Toggle(isOn: $showNumbers) {
                    Text("Show window numbers")
                    Text("Press 1 to 9 in the switcher to go straight to that window.")
                }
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
