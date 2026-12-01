import AppKit
import Carbon

@MainActor
final class SwitcherController {
    private let store: WindowStore
    private let thumbnailer = Thumbnailer()
    private let panel = SwitcherPanel()
    private var items: [SwitcherItem] = []
    private var selection = 0
    private var isActive = false
    private var pendingPresentation: DispatchWorkItem?
    private var swallowedKeys = Set<Int>()
    private var shortcuts = Preferences.shortcuts
    private var appShortcuts = Preferences.appShortcuts
    /// The windows that an app shortcut is going through, in a fixed order, and the one it brought to the front.
    private var appCycle: (bundleID: String, windows: [CGWindowID], index: Int)?
    /// The shortcut that opened the switcher: releasing its modifier switches.
    private var activeShortcut: SwitchShortcut?
    private var style = Preferences.style
    private var size = Preferences.size
    private var showNumbers = Preferences.showNumbers
    private var recorder: ((Int, CGEventFlags) -> Void)?

    /// Short delay before showing the panel, so that a quick press and release just switches to the previous window.
    private static let presentationDelay: TimeInterval = 0.12
    private static let animationCheckDelay: TimeInterval = 0.04
    /// The minimize animation lasts about half a second: the list is checked again once it's over.
    private static let refreshDelay: TimeInterval = 0.7
    /// Windows that were being minimized when the switcher opened, until macOS reports them as minimized.
    private var minimizingIDs = Set<CGWindowID>()
    private var pendingRefresh: DispatchWorkItem?

    init(store: WindowStore) {
        self.store = store
        panel.onHover = { [weak self] index in self?.select(index) }
        panel.onClick = { [weak self] index in
            self?.select(index)
            self?.confirm()
        }
        store.onChange = { [weak self] in self?.scheduleRefresh(after: 0.05) }
        panel.onAction = { [weak self] index, action in
            guard let self, self.isActive, self.items.indices.contains(index) else { return }
            self.select(index)
            switch action {
            case .close: self.closeWindow()
            case .minimize: self.toggleMinimized()
            case .quit: self.quitApp()
            }
        }
    }

    // MARK: - Shortcut

    func applyShortcut() {
        shortcuts = Preferences.shortcuts
        appShortcuts = Preferences.appShortcuts
        updateSymbolicHotKeys()
    }

    /// The event tap doesn't see the shortcuts while an app uses secure keyboard entry: the system ⌘⇥ works meanwhile.
    var isSecureInputEnabled = false {
        didSet {
            guard isSecureInputEnabled != oldValue else { return }
            updateSymbolicHotKeys()
        }
    }

    /// The system app switcher handles ⌘⇥ before the event tap sees it, so it's turned off while it's the shortcut.
    private func updateSymbolicHotKeys() {
        let disabled: [PrivateAPI.SymbolicHotKey] = if recorder != nil {
            PrivateAPI.SymbolicHotKey.allCases
        } else if isSecureInputEnabled {
            []
        } else {
            shortcuts.flatMap(\.conflictingSymbolicHotKeys)
        }
        let previouslyDisabled = Set(Preferences.disabledSymbolicHotKeys)
        for hotKey in PrivateAPI.SymbolicHotKey.allCases {
            if disabled.contains(hotKey) {
                PrivateAPI.setSymbolicHotKey(hotKey, enabled: false)
            } else if previouslyDisabled.contains(hotKey.rawValue) {
                PrivateAPI.setSymbolicHotKey(hotKey, enabled: true)
            }
        }
        Preferences.disabledSymbolicHotKeys = disabled.map(\.rawValue)
    }

    func restoreSymbolicHotKeys() {
        for rawValue in Preferences.disabledSymbolicHotKeys {
            if let hotKey = PrivateAPI.SymbolicHotKey(rawValue: rawValue) {
                PrivateAPI.setSymbolicHotKey(hotKey, enabled: true)
            }
        }
        Preferences.disabledSymbolicHotKeys = []
    }

    /// Key presses go to the recorder instead of the switcher until recording stops.
    func startRecording(_ recorder: @escaping (Int, CGEventFlags) -> Void) {
        cancel()
        self.recorder = recorder
        updateSymbolicHotKeys()
    }

    func stopRecording() {
        guard recorder != nil else { return }
        recorder = nil
        swallowedKeys = []
        updateSymbolicHotKeys()
    }

    // MARK: - Keyboard

    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if let recorder {
            if type == .keyDown {
                recorder(keyCode, flags)
                return true
            }
            return type == .keyUp
        }

        switch type {
        case .keyDown:
            if let shortcut = shortcuts.first(where: { $0.keyCode == keyCode && $0.isHeld(in: flags) }) {
                let backwards = flags.contains(.maskShift)
                if isActive {
                    move(backwards ? -1 : 1)
                } else if open(backwards: backwards) {
                    activeShortcut = shortcut
                } else {
                    return false
                }
                swallowedKeys.insert(keyCode)
                return true
            }
            if !isActive, let appShortcut = appShortcuts.first(where: { $0.matches(keyCode: keyCode, flags: flags) }) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    cycleWindows(of: appShortcut.bundleID)
                }
                swallowedKeys.insert(keyCode)
                return true
            }
            guard isActive else { return false }
            swallowedKeys.insert(keyCode)
            handleKey(keyCode, event: event)
            return true
        case .keyUp:
            return swallowedKeys.remove(keyCode) != nil || isActive
        case .flagsChanged:
            if isActive, let activeShortcut, !flags.contains(activeShortcut.modifier.flag) {
                confirm()
            }
            return false
        default:
            return false
        }
    }

    private static let numberKeys: [Int: Int] = [
        kVK_ANSI_1: 1, kVK_ANSI_2: 2, kVK_ANSI_3: 3, kVK_ANSI_4: 4, kVK_ANSI_5: 5,
        kVK_ANSI_6: 6, kVK_ANSI_7: 7, kVK_ANSI_8: 8, kVK_ANSI_9: 9,
        kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3, kVK_ANSI_Keypad4: 4, kVK_ANSI_Keypad5: 5,
        kVK_ANSI_Keypad6: 6, kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8, kVK_ANSI_Keypad9: 9,
    ]

    private func handleKey(_ keyCode: Int, event: CGEvent) {
        if showNumbers, let number = Self.numberKeys[keyCode] {
            if items.indices.contains(number - 1) {
                selection = number - 1
                confirm()
            }
            return
        }
        switch keyCode {
        case kVK_LeftArrow: move(-1)
        case kVK_RightArrow: move(1)
        case kVK_UpArrow: moveRow(-1)
        case kVK_DownArrow: moveRow(1)
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: confirm()
        case kVK_Escape: cancel()
        default:
            let character = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased()
            switch character {
            case "w": closeWindow()
            case "m": toggleMinimized()
            case "h": toggleHidden()
            case "q": quitApp()
            default: break
            }
        }
    }

    // MARK: - Switcher

    private func open(backwards: Bool) -> Bool {
        items = store.items()
        guard !items.isEmpty else { return false }
        isActive = true
        style = Preferences.style
        size = Preferences.size
        showNumbers = Preferences.showNumbers

        selectFirst(backwards: backwards)

        minimizingIDs = []
        let bounds = store.bounds(of: items.map(\.windowID))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.animationCheckDelay) { [weak self] in
            self?.dropMinimizingWindows(boundsAtOpen: bounds, backwards: backwards)
        }
        scheduleRefresh(after: Self.refreshDelay)

        let presentation = DispatchWorkItem { [weak self] in self?.present() }
        pendingPresentation = presentation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.presentationDelay, execute: presentation)
        return true
    }

    private func selectFirst(backwards: Bool) {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let first = items.count > 1 && items[0].pid == frontmost ? 1 : 0
        selection = backwards ? items.count - 1 : first
    }

    /// While the minimize animation runs, macOS still reports the window as not minimized, but its bounds change
    /// from one frame to the next. Those windows are treated as minimized, and not captured halfway through.
    private func dropMinimizingWindows(boundsAtOpen: [CGWindowID: CGRect], backwards: Bool) {
        guard isActive else { return }
        let bounds = store.bounds(of: items.map(\.windowID))
        let minimizing = Set(items.filter { !$0.isMinimized && bounds[$0.windowID]?.size != boundsAtOpen[$0.windowID]?.size }.map(\.windowID))
        minimizingIDs = minimizing
        if !minimizing.isEmpty {
            items = treatingMinimizing(items)
            guard !items.isEmpty else {
                cancel()
                return
            }
            selectFirst(backwards: backwards)
        }
        if style == .thumbnails {
            thumbnailer.capture(Array(items.prefix(60).map(\.windowID)), skipping: minimizing, width: size.thumbnailWidth) { [weak self] id, image in
                self?.panel.setThumbnail(image, for: id)
            }
        }
    }

    private func treatingMinimizing(_ list: [SwitcherItem]) -> [SwitcherItem] {
        guard !minimizingIDs.isEmpty else { return list }
        if !Preferences.showMinimized {
            return list.filter { !minimizingIDs.contains($0.windowID) }
        }
        var result = list
        for index in result.indices where minimizingIDs.contains(result[index].windowID) {
            result[index].isMinimized = true
        }
        return WindowStore.minimizedLast(result)
    }

    private func scheduleRefresh(after delay: TimeInterval) {
        guard isActive else { return }
        pendingRefresh?.cancel()
        let refresh = DispatchWorkItem { [weak self] in self?.refreshItems() }
        pendingRefresh = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: refresh)
    }

    /// Follows windows minimized, restored, opened or closed while the switcher is open.
    private func refreshItems() {
        guard isActive else { return }
        let fresh = store.items()
        minimizingIDs.subtract(fresh.filter(\.isMinimized).map(\.windowID))
        let updated = treatingMinimizing(fresh)
        let signature = { (list: [SwitcherItem]) in list.map { "\($0.windowID):\($0.isMinimized):\($0.isHidden):\($0.title)" } }
        guard signature(updated) != signature(items) else { return }

        let before = Dictionary(items.map { ($0.windowID, $0.isMinimized) }, uniquingKeysWith: { first, _ in first })
        let selectedID = selected?.windowID
        items = updated
        guard !items.isEmpty else {
            cancel()
            return
        }
        selection = items.firstIndex { $0.windowID == selectedID } ?? min(selection, items.count - 1)

        for item in items where item.isMinimized && before[item.windowID] == false {
            thumbnailer.discardRecent(item.windowID)
        }
        if style == .thumbnails {
            let shown = items.filter { !$0.isMinimized && before[$0.windowID] != false }.map(\.windowID)
            thumbnailer.recapture(shown, width: size.thumbnailWidth) { [weak self] id, image in
                self?.panel.setThumbnail(image, for: id)
            }
        }
        if panel.isVisible { present() }
    }

    private func present() {
        guard isActive else { return }
        panel.show(items, selection: selection, style: style, size: size, showNumbers: showNumbers) { [thumbnailer] id in
            thumbnailer.image(for: id)
        }
    }

    private func reloadPanel() {
        guard !items.isEmpty else {
            cancel()
            return
        }
        selection = min(selection, items.count - 1)
        if panel.isVisible { present() }
    }

    private func select(_ index: Int) {
        guard isActive, items.indices.contains(index), index != selection else { return }
        selection = index
        panel.select(index, items: items)
    }

    private func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        select((selection + delta + items.count) % items.count)
    }

    private func moveRow(_ delta: Int) {
        let target = selection + delta * panel.columns
        if items.indices.contains(target) { select(target) }
    }

    func confirm() {
        guard isActive else { return }
        let item = items.indices.contains(selection) ? items[selection] : nil
        dismiss()
        if let item {
            store.noteFocused(item.windowID)
            WindowActions.focus(item)
        }
    }

    func cancel() {
        dismiss()
    }

    private func dismiss() {
        isActive = false
        activeShortcut = nil
        pendingPresentation?.cancel()
        pendingPresentation = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
        minimizingIDs = []
        panel.hide()
        items = []
    }

    // MARK: - App shortcuts

    /// The first press shows the most recently used window of the app, the next ones go through the others.
    private func cycleWindows(of bundleID: String) {
        let windows = store.items(ofApp: bundleID)
        guard !windows.isEmpty else {
            appCycle = nil
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
               !PrivateAPI.makeFrontProcess(pid: app.processIdentifier) {
                app.activate()
            }
            return
        }
        let ids = windows.map(\.windowID)
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
        let order: [CGWindowID]
        let next: Int
        if let cycle = appCycle, cycle.bundleID == bundleID, isFrontmost,
           store.mostRecentWindow == cycle.windows[cycle.index] {
            order = cycle.windows.filter(ids.contains) + ids.filter { !cycle.windows.contains($0) }
            let current = order.firstIndex(of: cycle.windows[cycle.index]) ?? -1
            next = (current + 1) % order.count
        } else {
            order = ids
            next = isFrontmost && ids.count > 1 && store.mostRecentWindow == ids[0] ? 1 : 0
        }
        appCycle = (bundleID, order, next)
        guard let item = windows.first(where: { $0.windowID == order[next] }) else { return }
        store.noteFocused(item.windowID)
        WindowActions.focus(item)
    }

    // MARK: - Window actions

    private var selected: SwitcherItem? {
        items.indices.contains(selection) ? items[selection] : nil
    }

    private func closeWindow() {
        guard let item = selected, !item.isSystemAgent else { return }
        WindowActions.close(item)
        store.remove(item.windowID)
        items.remove(at: selection)
        reloadPanel()
    }

    private func toggleMinimized() {
        guard let item = selected, !item.isSystemAgent else { return }
        let minimized = !item.isMinimized
        WindowActions.setMinimized(item, minimized)
        store.setMinimized(item.windowID, minimized)
        if minimized, !Preferences.showMinimized {
            items.remove(at: selection)
        } else {
            items[selection].isMinimized = minimized
            items = WindowStore.minimizedLast(items)
        }
        reloadPanel()
    }

    private func toggleHidden() {
        guard let item = selected, item.ownWindow == nil, !item.isSystemAgent else { return }
        let hidden = !item.app.isHidden
        if hidden { item.app.hide() } else { item.app.unhide() }
        if hidden, !Preferences.showHidden {
            items.removeAll { $0.pid == item.pid }
        } else {
            for index in items.indices where items[index].pid == item.pid {
                items[index].isHidden = hidden
            }
        }
        reloadPanel()
    }

    private func quitApp() {
        guard let item = selected, item.ownWindow == nil, !item.isSystemAgent else { return }
        item.app.terminate()
        items.removeAll { $0.pid == item.pid }
        reloadPanel()
    }
}
