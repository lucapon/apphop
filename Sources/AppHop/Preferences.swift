import AppKit
import Carbon

enum HoldModifier: String, CaseIterable, Identifiable {
    case option, command, control

    var id: Self { self }

    var symbol: String {
        switch self {
        case .option: "⌥"
        case .command: "⌘"
        case .control: "⌃"
        }
    }

    var flag: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .command: .maskCommand
        case .control: .maskControl
        }
    }

    static let allFlags: CGEventFlags = [.maskAlternate, .maskCommand, .maskControl]
}

/// Hold the modifier and press the key to open the switcher; release the modifier to switch.
struct SwitchShortcut: Equatable {
    static let defaultValue = SwitchShortcut(modifier: .option, keyCode: kVK_Tab)
    static let defaultList = [defaultValue]
    static let systemSwitcher = SwitchShortcut(modifier: .command, keyCode: kVK_Tab)

    let modifier: HoldModifier
    let keyCode: Int

    var displayString: String {
        keys.joined()
    }

    var keys: [String] {
        [modifier.symbol, KeyNames.name(for: keyCode)]
    }

    /// The modifier is held, without the other modifiers (except ⇧, which goes back).
    func isHeld(in flags: CGEventFlags) -> Bool {
        flags.intersection(HoldModifier.allFlags) == modifier.flag
    }

    /// The system shortcuts that would fire instead of this one.
    var conflictingSymbolicHotKeys: [PrivateAPI.SymbolicHotKey] {
        guard modifier == .command else { return [] }
        switch keyCode {
        case kVK_Tab: return [.commandTab, .commandShiftTab]
        case kVK_ANSI_Grave, kVK_ISO_Section: return [.commandKeyAboveTab]
        default: return []
        }
    }
}

/// Brings the windows of an app to the front, one after another at each press.
struct AppShortcut: Equatable {
    static let modifierFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    private static let symbols: [(CGEventFlags, String)] = [
        (.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘"),
    ]

    let bundleID: String
    let modifiers: CGEventFlags
    let keyCode: Int

    init(bundleID: String, modifiers: CGEventFlags, keyCode: Int) {
        self.bundleID = bundleID
        self.modifiers = modifiers.intersection(Self.modifierFlags)
        self.keyCode = keyCode
    }

    var keys: [String] {
        Self.symbols.filter { modifiers.contains($0.0) }.map(\.1) + [KeyNames.name(for: keyCode)]
    }

    var displayString: String {
        keys.joined()
    }

    func matches(keyCode: Int, flags: CGEventFlags) -> Bool {
        keyCode == self.keyCode && flags.intersection(Self.modifierFlags) == modifiers
    }

    func hasSameKeys(as other: AppShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    /// Also with ⇧, which goes back in the switcher.
    func conflicts(with shortcut: SwitchShortcut) -> Bool {
        keyCode == shortcut.keyCode && modifiers.subtracting(.maskShift) == shortcut.modifier.flag
    }
}

enum SwitcherStyle: String, CaseIterable, Identifiable {
    case thumbnails, icons

    var id: Self { self }

    var title: String {
        switch self {
        case .thumbnails: "Window previews"
        case .icons: "App icons"
        }
    }
}

enum SwitcherSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: Self { self }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    var thumbnailWidth: CGFloat {
        switch self {
        case .small: 170
        case .medium: 230
        case .large: 300
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .small: 56
        case .medium: 72
        case .large: 96
        }
    }
}

enum WindowScope: String, CaseIterable, Identifiable {
    case allSpaces, currentSpace

    var id: Self { self }

    var title: String {
        switch self {
        case .allSpaces: "All Spaces"
        case .currentSpace: "Current Space only"
        }
    }
}

enum Preferences {
    enum Key {
        static let shortcuts = "shortcuts"
        static let appShortcuts = "appShortcuts"
        static let legacyHoldModifier = "holdModifier"
        static let legacyKeyCode = "keyCode"
        static let style = "style"
        static let size = "size"
        static let windowScope = "windowScope"
        static let showMinimized = "showMinimized"
        static let showHidden = "showHidden"
        static let onePerApp = "onePerApp"
        static let showNumbers = "showNumbers"
        static let excludedApps = "excludedApps"
        static let disabledSymbolicHotKeys = "disabledSymbolicHotKeys"
        static let askedScreenRecording = "askedScreenRecording"
        static let checkForUpdates = "checkForUpdates"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.style: SwitcherStyle.thumbnails.rawValue,
            Key.size: SwitcherSize.medium.rawValue,
            Key.windowScope: WindowScope.allSpaces.rawValue,
            Key.showMinimized: true,
            Key.showHidden: true,
            Key.onePerApp: false,
            Key.showNumbers: true,
            Key.checkForUpdates: true,
        ])
    }

    static var shortcuts: [SwitchShortcut] {
        get {
            let defaults = UserDefaults.standard
            guard let stored = defaults.array(forKey: Key.shortcuts) as? [[String: Any]] else {
                return legacyShortcut.map { [$0] } ?? SwitchShortcut.defaultList
            }
            return stored.compactMap { entry -> SwitchShortcut? in
                guard let modifier = (entry["modifier"] as? String).flatMap(HoldModifier.init(rawValue:)),
                      let keyCode = entry["keyCode"] as? Int
                else { return nil }
                return SwitchShortcut(modifier: modifier, keyCode: keyCode)
            }
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue.map { ["modifier": $0.modifier.rawValue, "keyCode": $0.keyCode] }, forKey: Key.shortcuts)
            defaults.removeObject(forKey: Key.legacyHoldModifier)
            defaults.removeObject(forKey: Key.legacyKeyCode)
        }
    }

    static var appShortcuts: [AppShortcut] {
        get {
            let stored = UserDefaults.standard.array(forKey: Key.appShortcuts) as? [[String: Any]] ?? []
            return stored.compactMap { entry in
                guard let bundleID = entry["bundleID"] as? String,
                      let modifiers = entry["modifiers"] as? Int,
                      let keyCode = entry["keyCode"] as? Int
                else { return nil }
                return AppShortcut(bundleID: bundleID, modifiers: CGEventFlags(rawValue: UInt64(modifiers)), keyCode: keyCode)
            }
        }
        set {
            let stored = newValue.map { ["bundleID": $0.bundleID, "modifiers": Int($0.modifiers.rawValue), "keyCode": $0.keyCode] as [String: Any] }
            UserDefaults.standard.set(stored, forKey: Key.appShortcuts)
        }
    }

    /// The single shortcut saved by version 1.0.
    private static var legacyShortcut: SwitchShortcut? {
        let defaults = UserDefaults.standard
        guard let modifier = defaults.string(forKey: Key.legacyHoldModifier).flatMap(HoldModifier.init(rawValue:)),
              defaults.object(forKey: Key.legacyKeyCode) != nil
        else { return nil }
        return SwitchShortcut(modifier: modifier, keyCode: defaults.integer(forKey: Key.legacyKeyCode))
    }

    static var style: SwitcherStyle {
        UserDefaults.standard.string(forKey: Key.style).flatMap(SwitcherStyle.init(rawValue:)) ?? .thumbnails
    }

    static var size: SwitcherSize {
        UserDefaults.standard.string(forKey: Key.size).flatMap(SwitcherSize.init(rawValue:)) ?? .medium
    }

    static var windowScope: WindowScope {
        UserDefaults.standard.string(forKey: Key.windowScope).flatMap(WindowScope.init(rawValue:)) ?? .allSpaces
    }

    static var showMinimized: Bool {
        UserDefaults.standard.bool(forKey: Key.showMinimized)
    }

    static var showHidden: Bool {
        UserDefaults.standard.bool(forKey: Key.showHidden)
    }

    static var showNumbers: Bool {
        UserDefaults.standard.bool(forKey: Key.showNumbers)
    }

    static var checkForUpdates: Bool {
        UserDefaults.standard.bool(forKey: Key.checkForUpdates)
    }

    static var onePerApp: Bool {
        UserDefaults.standard.bool(forKey: Key.onePerApp)
    }

    static var excludedApps: [String] {
        get { UserDefaults.standard.stringArray(forKey: Key.excludedApps) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Key.excludedApps) }
    }

    /// Kept on disk so that the system shortcuts can be restored if the app didn't quit cleanly.
    static var disabledSymbolicHotKeys: [Int32] {
        get { (UserDefaults.standard.array(forKey: Key.disabledSymbolicHotKeys) as? [NSNumber])?.map(\.int32Value) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Key.disabledSymbolicHotKeys) }
    }

    static var askedScreenRecording: Bool {
        get { UserDefaults.standard.bool(forKey: Key.askedScreenRecording) }
        set { UserDefaults.standard.set(newValue, forKey: Key.askedScreenRecording) }
    }
}

enum KeyNames {
    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    static func name(for keyCode: Int) -> String {
        if let name = specialKeys[keyCode] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutPointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return "#\(keyCode)" }

        let layoutData = Unmanaged<CFData>.fromOpaque(layoutPointer).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layoutData.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return "#\(keyCode)" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}
