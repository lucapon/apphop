import AppKit
import Sparkle

/// Checks GitHub for new versions with Sparkle, which downloads, verifies and installs them when the user asks to.
@MainActor
final class UpdateChecker: NSObject, ObservableObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    static let shared = UpdateChecker()

    @Published private(set) var availableVersion: String?
    @Published private(set) var isChecking = false
    @Published private(set) var lastCheckFailed = false
    @Published private(set) var lastCheck: Date?

    static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    /// Before Sparkle, the setting was stored under this key.
    private static let legacyCheckKey = "checkForUpdates"

    private var controller: SPUStandardUpdaterController!

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    }

    private var updater: SPUUpdater { controller.updater }

    var automaticallyChecks: Bool {
        get { updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            updater.automaticallyChecksForUpdates = newValue
        }
    }

    func start() {
        controller.startUpdater()
        if let enabled = UserDefaults.standard.object(forKey: Self.legacyCheckKey) as? Bool {
            updater.automaticallyChecksForUpdates = enabled
            UserDefaults.standard.removeObject(forKey: Self.legacyCheckKey)
        }
        lastCheck = updater.lastUpdateCheckDate
    }

    /// Opens Sparkle's window, which offers to install the new version or says the app is up to date.
    func showUpdate() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    /// Checks without showing any window: the result is published for the menu and the settings.
    func checkInBackground() {
        guard !updater.sessionInProgress else { return }
        isChecking = true
        updater.checkForUpdateInformation()
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        availableVersion = item.displayVersionString
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        availableVersion = nil
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        isChecking = false
        lastCheck = updater.lastUpdateCheckDate
        let code = (error as NSError?)?.code
        lastCheckFailed = error != nil && ![
            Int(SUError.noUpdateError.rawValue),
            Int(SUError.installationCanceledError.rawValue),
            Int(SUError.installationAuthorizeLaterError.rawValue),
        ].contains(code)
    }

    /// A menu bar app shouldn't pop up a window on its own: scheduled checks only show the update in the menu
    /// and in the settings.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }
}
