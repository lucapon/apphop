import AppKit

/// Accessibility calls can block while the target app is busy, so they run off the main thread.
enum WindowActions {
    private static let queue = DispatchQueue(label: "AppHop.actions", qos: .userInteractive)

    static func focus(_ item: SwitcherItem) {
        if let window = item.ownWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            return
        }
        guard let element = item.element else { return }
        queue.async {
            if item.app.isHidden {
                item.app.unhide()
            }
            if item.isMinimized {
                AX.setMinimized(element, false)
            }
            if !PrivateAPI.makeFrontWindow(pid: item.pid, windowID: item.windowID) {
                item.app.activate()
            }
            AX.raise(element)
        }
    }

    static func close(_ item: SwitcherItem) {
        if let window = item.ownWindow {
            window.performClose(nil)
            return
        }
        guard let element = item.element else { return }
        queue.async { AX.close(element) }
    }

    static func setMinimized(_ item: SwitcherItem, _ minimized: Bool) {
        if let window = item.ownWindow {
            if minimized { window.miniaturize(nil) } else { window.deminiaturize(nil) }
            return
        }
        guard let element = item.element else { return }
        queue.async { AX.setMinimized(element, minimized) }
    }
}
