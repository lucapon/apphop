import AppKit

/// Accessibility calls can block while the target app is busy, so they run off the main thread.
enum WindowActions {
    private static let queue = DispatchQueue(label: "AppHop.actions", qos: .userInteractive)

    static func focus(_ item: SwitcherItem) {
        queue.async {
            if item.app.isHidden {
                item.app.unhide()
            }
            if item.isMinimized {
                AX.setMinimized(item.element, false)
            }
            if !PrivateAPI.makeFrontWindow(pid: item.pid, windowID: item.windowID) {
                item.app.activate()
            }
            AX.raise(item.element)
        }
    }

    static func close(_ item: SwitcherItem) {
        queue.async { AX.close(item.element) }
    }

    static func setMinimized(_ item: SwitcherItem, _ minimized: Bool) {
        queue.async { AX.setMinimized(item.element, minimized) }
    }
}
