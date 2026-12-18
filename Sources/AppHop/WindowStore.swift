import AppKit
@preconcurrency import ApplicationServices

struct TrackedWindow {
    let id: CGWindowID
    let pid: pid_t
    let element: AXUIElement
    var title: String
    var isMinimized: Bool
}

struct SwitcherItem {
    let windowID: CGWindowID
    /// Nil for AppHop's own windows, which are managed through `ownWindow` instead of accessibility.
    let element: AXUIElement?
    let app: NSRunningApplication
    var ownWindow: NSWindow?
    var title: String
    var isMinimized: Bool
    var isHidden: Bool
    /// Mission Control position of the window's Space, when it isn't the current one.
    var spaceNumber: Int?
    /// A background agent of macOS, like the one showing the permission dialogs: its windows can't be closed,
    /// minimized or quit from here, and it has no name of its own, so the window title stands in.
    var isSystemAgent = false

    var pid: pid_t { app.processIdentifier }
    var appName: String { isSystemAgent ? title : app.localizedName ?? "" }
}

/// Keeps track of the windows of the running apps and of the order in which they were used.
@MainActor
final class WindowStore {
    private var windows: [CGWindowID: TrackedWindow] = [:]
    /// Windows focused since launch, most recent first. The others follow in z-order.
    private var recent: [CGWindowID] = []
    private var apps: [pid_t: NSRunningApplication] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var pendingObservers = Set<pid_t>()
    private var systemAgents: [pid_t: Bool] = [:]
    /// Called when windows are minimized, restored, opened or closed, so that an open switcher can follow.
    var onChange: (() -> Void)?
    /// When each window was last minimized or restored, so that an older discovery doesn't undo it.
    private var minimizedChanges: [CGWindowID: Date] = [:]
    private var isStarted = false
    /// How long after AppHop minimizes a window it may still be on screen, while the animation runs.
    private static let minimizeAnimationTime: TimeInterval = 2
    private let queue = DispatchQueue(label: "AppHop.discovery", qos: .userInitiated, attributes: .concurrent)

    private nonisolated static let appNotifications = [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
    ]

    func start() {
        guard !isStarted else { return }
        isStarted = true

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.trackLaunched(app) }
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.untrack(app.processIdentifier) }
        }
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.noteActivation(of: app) }
        }
        center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }

        for app in NSWorkspace.shared.runningApplications {
            track(app)
        }
        if let front = NSWorkspace.shared.frontmostApplication {
            noteActivation(of: front)
        }
    }

    func noteFocused(_ id: CGWindowID) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
    }

    func setMinimized(_ id: CGWindowID, _ minimized: Bool) {
        windows[id]?.isMinimized = minimized
        minimizedChanges[id] = Date()
    }

    func bounds(of ids: [CGWindowID]) -> [CGWindowID: CGRect] {
        guard !ids.isEmpty else { return [:] }
        var pointers = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let array = CFArrayCreate(nil, &pointers, pointers.count, nil) else { return [:] }
        let list = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] ?? []
        var result: [CGWindowID: CGRect] = [:]
        for info in list {
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { continue }
            result[id] = bounds
        }
        return result
    }

    func remove(_ id: CGWindowID) {
        windows[id] = nil
        minimizedChanges[id] = nil
        recent.removeAll { $0 == id }
    }

    // MARK: - Switcher items

    var mostRecentWindow: CGWindowID? {
        recent.first
    }

    /// With an app, all of its windows, regardless of the switcher settings.
    func items(ofApp bundleID: String? = nil) -> [SwitcherItem] {
        let forApp = bundleID != nil
        let cgWindows = currentCGWindows()
        for id in windows.keys where cgWindows[id] == nil {
            windows[id] = nil
            minimizedChanges[id] = nil
        }
        let ownWindows = Self.ownWindows().filter { cgWindows[$0.key] != nil }
        recent.removeAll { windows[$0] == nil && ownWindows[$0] == nil }

        for pid in apps.keys {
            createObserver(for: pid)
        }
        let unknownApps = Set(cgWindows.values.filter { $0.isOnScreen && $0.layer == 0 && windows[$0.id] == nil }.map(\.pid))
        for pid in unknownApps where pid != getpid() {
            if apps[pid] != nil {
                discover(pid, probeOtherSpaces: false)
            } else if let app = NSRunningApplication(processIdentifier: pid) {
                track(app)
            }
        }

        var layout = PrivateAPI.spaceLayout()
        layout.followSwitch(toSpacesOf: cgWindows.values.filter { $0.isOnScreen && $0.layer == 0 }.map { PrivateAPI.spaces(of: $0.id) })
        let excluded = Set(Preferences.excludedApps)
        let scope = Preferences.windowScope
        let showMinimized = Preferences.showMinimized
        let showHidden = Preferences.showHidden
        let onePerApp = Preferences.onePerApp

        let recentSet = Set(recent)
        let others = (Array(windows.keys) + ownWindows.keys)
            .filter { !recentSet.contains($0) }
            .sorted { cgWindows[$0]!.zIndex < cgWindows[$1]!.zIndex }

        var result: [SwitcherItem] = []
        var appsShown = Set<pid_t>()
        for id in recent + others {
            if let ownWindow = ownWindows[id] {
                if forApp { continue }
                if ownWindow.isMiniaturized, !showMinimized { continue }
                if NSApp.isHidden, !showHidden { continue }
                let spaces = PrivateAPI.spaces(of: id)
                let isOnCurrentSpace = spaces.isEmpty || spaces.contains(where: layout.current.contains)
                if scope == .currentSpace, !isOnCurrentSpace, !ownWindow.isMiniaturized { continue }
                var spaceNumber: Int?
                if !isOnCurrentSpace, layout.ordered.count > 1, let space = spaces.first,
                   let index = layout.ordered.firstIndex(of: space) {
                    spaceNumber = index + 1
                }
                result.append(SwitcherItem(
                    windowID: id, element: nil, app: .current, ownWindow: ownWindow,
                    title: Self.switcherTitle(of: ownWindow), isMinimized: ownWindow.isMiniaturized, isHidden: NSApp.isHidden,
                    spaceNumber: spaceNumber
                ))
                continue
            }
            guard var window = windows[id], let app = apps[window.pid], let cgWindow = cgWindows[id] else { continue }
            // A window on screen isn't minimized, unless AppHop has just started minimizing it.
            if window.isMinimized, cgWindow.isOnScreen,
               -(minimizedChanges[id] ?? .distantPast).timeIntervalSinceNow > Self.minimizeAnimationTime {
                window.isMinimized = false
                windows[id]?.isMinimized = false
            }
            guard cgWindow.layer == 0, cgWindow.bounds.width >= 50, cgWindow.bounds.height >= 50 else { continue }
            if let bundleID, app.bundleIdentifier != bundleID { continue }
            if !forApp, let bundleID = app.bundleIdentifier, excluded.contains(bundleID) { continue }

            let isHidden = app.isHidden
            if window.isMinimized, !showMinimized, !forApp { continue }
            if isHidden, !showHidden, !forApp { continue }

            let spaces = PrivateAPI.spaces(of: id)
            let isVisibleWindow = !window.isMinimized && !isHidden
            // Inactive tabs of a tabbed window are windows without a Space.
            if spaces.isEmpty, isVisibleWindow { continue }
            let isOnCurrentSpace = spaces.isEmpty || spaces.contains(where: layout.current.contains)
            if scope == .currentSpace, !isOnCurrentSpace, isVisibleWindow, !forApp { continue }

            if onePerApp, !forApp, !appsShown.insert(window.pid).inserted { continue }

            var spaceNumber: Int?
            if !isOnCurrentSpace, layout.ordered.count > 1, let space = spaces.first,
               let index = layout.ordered.firstIndex(of: space) {
                spaceNumber = index + 1
            }
            result.append(SwitcherItem(
                windowID: id, element: window.element, app: app,
                title: window.title.isEmpty ? (app.localizedName ?? "") : window.title,
                isMinimized: window.isMinimized, isHidden: isHidden, spaceNumber: spaceNumber,
                isSystemAgent: isSystemAgent(app)
            ))
        }
        return Self.minimizedLast(result)
    }

    private func isSystemAgent(_ app: NSRunningApplication) -> Bool {
        if let cached = systemAgents[app.processIdentifier] { return cached }
        let bundle = app.bundleURL.flatMap(Bundle.init(url:))
        let result = app.activationPolicy == .accessory
            && app.bundleURL?.path.hasPrefix("/System/") == true
            && bundle?.object(forInfoDictionaryKey: "CFBundleIconFile") == nil
            && bundle?.object(forInfoDictionaryKey: "CFBundleIconName") == nil
        systemAgents[app.processIdentifier] = result
        return result
    }

    static func minimizedLast(_ items: [SwitcherItem]) -> [SwitcherItem] {
        items.filter { !$0.isMinimized } + items.filter(\.isMinimized)
    }

    /// AppHop's own titled windows, like Settings. They can't be read through accessibility from the main thread.
    private static func ownWindows() -> [CGWindowID: NSWindow] {
        var result: [CGWindowID: NSWindow] = [:]
        for window in NSApp.windows where !(window is NSPanel) && window.styleMask.contains(.titled)
            && (window.isVisible || window.isMiniaturized) && window.windowNumber > 0 {
            result[CGWindowID(window.windowNumber)] = window
        }
        return result
    }

    /// The settings window's title is the name of the selected pane.
    private static func switcherTitle(of window: NSWindow) -> String {
        window.identifier == SettingsWindowController.windowIdentifier ? "Settings" : window.title
    }

    private struct CGWindow {
        let id: CGWindowID
        let pid: pid_t
        let zIndex: Int
        let layer: Int
        let bounds: CGRect
        let isOnScreen: Bool
    }

    private func currentCGWindows() -> [CGWindowID: CGWindow] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var result: [CGWindowID: CGWindow] = [:]
        for (index, info) in list.enumerated() {
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value, result[id] == nil,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            else { continue }
            var bounds = CGRect.zero
            if let dictionary = info[kCGWindowBounds as String] as? NSDictionary {
                bounds = CGRect(dictionaryRepresentation: dictionary) ?? .zero
            }
            result[id] = CGWindow(
                id: id, pid: pid, zIndex: index,
                layer: (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                bounds: bounds,
                isOnScreen: (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
            )
        }
        return result
    }

    // MARK: - Tracking

    /// Menu bar apps and system agents (like the permission dialogs) are tracked too, for their titled windows.
    private func track(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != getpid(), app.activationPolicy != .prohibited, !app.isTerminated else { return }
        apps[pid] = app
        createObserver(for: pid)
        discover(pid, probeOtherSpaces: true)
    }

    /// A newly launched app may not be ready for accessibility yet, or become a regular app only later.
    private func trackLaunched(_ app: NSRunningApplication) {
        for delay in [0.5, 2, 5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated { self?.track(app) }
            }
        }
    }

    private func untrack(_ pid: pid_t) {
        apps[pid] = nil
        systemAgents[pid] = nil
        if let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        for (id, window) in windows where window.pid == pid {
            windows[id] = nil
            minimizedChanges[id] = nil
        }
        recent.removeAll { windows[$0] == nil }
    }

    private func noteActivation(of app: NSRunningApplication) {
        let pid = app.processIdentifier
        if apps[pid] == nil {
            track(app)
        } else {
            createObserver(for: pid)
        }
        queue.async { [weak self] in
            guard let window = AX.focusedWindow(of: AXUIElementCreateApplication(pid)),
                  let id = PrivateAPI.windowID(of: window)
            else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.noteFocused(id) }
            }
        }
    }

    private func discover(_ pid: pid_t, probeOtherSpaces: Bool) {
        let started = Date()
        queue.async { [weak self] in
            var elements = AX.windows(of: AXUIElementCreateApplication(pid))
            if probeOtherSpaces {
                elements += PrivateAPI.windowElements(pid: pid, where: AX.isSwitchableWindow)
            }
            let found = elements.compactMap { Self.makeWindow($0, pid: pid) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.merge(found, pid: pid, readSince: started) }
            }
        }
    }

    private func discoverWindow(_ element: AXUIElement, pid: pid_t, focused: Bool) {
        let started = Date()
        queue.async { [weak self] in
            guard let window = Self.makeWindow(element, pid: pid) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.merge([window], pid: pid, readSince: started)
                    if focused { self?.noteFocused(window.id) }
                }
            }
        }
    }

    private nonisolated static func makeWindow(_ element: AXUIElement, pid: pid_t) -> TrackedWindow? {
        guard AX.isSwitchableWindow(element), let id = PrivateAPI.windowID(of: element) else { return nil }
        return TrackedWindow(id: id, pid: pid, element: element, title: AX.title(of: element), isMinimized: AX.isMinimized(element))
    }

    private func merge(_ found: [TrackedWindow], pid: pid_t, readSince started: Date) {
        guard apps[pid] != nil else { return }
        var added = false
        for window in found {
            if windows[window.id] == nil {
                windows[window.id] = window
                observe(window)
                added = true
            } else {
                windows[window.id]?.title = window.title
                if (minimizedChanges[window.id] ?? .distantPast) < started {
                    windows[window.id]?.isMinimized = window.isMinimized
                }
            }
        }
        if added { onChange?() }
    }

    // MARK: - Accessibility notifications

    private var refcon: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    /// Creating the observer fails while the app is launching or busy: it's retried when the switcher opens
    /// and when the app is activated, otherwise its windows would never follow minimizing, closing or renaming.
    private func createObserver(for pid: pid_t) {
        guard observers[pid] == nil, pendingObservers.insert(pid).inserted else { return }
        nonisolated(unsafe) let refcon = refcon
        queue.async { [weak self] in
            let observer = Self.makeObserver(pid: pid, refcon: refcon)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.install(observer, for: pid) }
            }
        }
    }

    private nonisolated static func makeObserver(pid: pid_t, refcon: UnsafeMutableRawPointer) -> AXObserver? {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, refcon in
            guard let refcon else { return }
            let store = Unmanaged<WindowStore>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { store.handle(notification as String, element: element) }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        for name in appNotifications {
            guard AXObserverAddNotification(observer, appElement, name as CFString, refcon) == .success else { return nil }
        }
        return observer
    }

    private func install(_ observer: AXObserver?, for pid: pid_t) {
        pendingObservers.remove(pid)
        guard let observer, apps[pid] != nil, observers[pid] == nil else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
        for window in windows.values where window.pid == pid {
            observe(window)
        }
    }

    private func observe(_ window: TrackedWindow) {
        guard let observer = observers[window.pid] else { return }
        for name in Self.windowNotifications {
            AXObserverAddNotification(observer, window.element, name as CFString, refcon)
        }
    }

    private func handle(_ notification: String, element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)

        switch notification {
        case kAXFocusedWindowChangedNotification:
            guard let id = PrivateAPI.windowID(of: element) else { return }
            if windows[id] == nil {
                discoverWindow(element, pid: pid, focused: true)
            } else {
                noteFocused(id)
            }
        case kAXWindowCreatedNotification:
            discoverWindow(element, pid: pid, focused: false)
        case kAXUIElementDestroyedNotification:
            if let id = trackedID(of: element) {
                remove(id)
                onChange?()
            }
        case kAXTitleChangedNotification:
            if let id = trackedID(of: element) { windows[id]?.title = AX.title(of: element) }
        case kAXWindowMiniaturizedNotification:
            if let id = trackedID(of: element) {
                setMinimized(id, true)
                onChange?()
            }
        case kAXWindowDeminiaturizedNotification:
            if let id = trackedID(of: element) {
                setMinimized(id, false)
                onChange?()
            }
        default:
            break
        }
    }

    private func trackedID(of element: AXUIElement) -> CGWindowID? {
        if let id = PrivateAPI.windowID(of: element), windows[id] != nil { return id }
        return windows.values.first { CFEqual($0.element, element) }?.id
    }
}
