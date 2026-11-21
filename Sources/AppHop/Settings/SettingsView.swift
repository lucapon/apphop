import AppKit
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appShortcuts, appearance, windows, updates

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appShortcuts: "App Shortcuts"
        case .appearance: "Appearance"
        case .windows: "Windows"
        case .updates: "Updates"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appShortcuts: "command"
        case .appearance: "paintbrush"
        case .windows: "macwindow.on.rectangle"
        case .updates: "arrow.down.circle"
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
                case .updates: UpdatesSettingsView(model: model)
                }
            }
            .navigationTitle(pane.title)
        }
        .frame(width: 700, height: 600)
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
