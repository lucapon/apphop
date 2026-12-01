import AppKit
import Carbon

/// While an app uses secure keyboard entry, usually for a password field, macOS doesn't pass the key presses
/// to the event tap. Apps sometimes forget to turn it off, which leaves the shortcuts not working.
@MainActor
final class SecureInputMonitor {
    var onChange: ((_ isEnabled: Bool, _ owner: NSRunningApplication?) -> Void)?
    private var state: (isEnabled: Bool, pid: pid_t?) = (false, nil)
    private var timer: Timer?

    func start() {
        update()
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 0.3
        self.timer = timer
    }

    private func update() {
        let isEnabled = IsSecureEventInputEnabled()
        let session = isEnabled ? CGSessionCopyCurrentDictionary() as? [String: Any] : nil
        let pid = (session?["kCGSSessionSecureInputPID"] as? NSNumber).map { pid_t($0.int32Value) }
        guard isEnabled != state.isEnabled || pid != state.pid else { return }
        state = (isEnabled, pid)
        onChange?(isEnabled, pid.flatMap(NSRunningApplication.init(processIdentifier:)))
    }
}
