import AppKit

typealias CGSConnectionID = UInt32
typealias CGSSpaceID = UInt64

struct SpaceLayout {
    /// All the Spaces of all the displays, in the order shown by Mission Control.
    var ordered: [CGSSpaceID] = []
    /// The Space currently shown on each display.
    var current: Set<CGSSpaceID> = []
    /// The Spaces of each display.
    var displays: [[CGSSpaceID]] = []

    /// While the animation that switches Space runs, macOS still reports the previous Space as the current one,
    /// but the windows of the next Space are already on screen.
    mutating func followSwitch(toSpacesOf onScreenWindows: [[CGSSpaceID]]) {
        let reported = current
        for spaces in onScreenWindows where !spaces.contains(where: reported.contains) {
            guard let next = spaces.first, let display = displays.first(where: { $0.contains(next) }) else { continue }
            current.subtract(display)
            current.insert(next)
        }
    }
}

/// Undocumented APIs of HIServices and SkyLight, loaded at runtime so that a missing symbol
/// disables a feature instead of crashing the app.
enum PrivateAPI {
    enum SymbolicHotKey: Int32, CaseIterable {
        case commandTab = 1
        case commandShiftTab = 2
        case commandKeyAboveTab = 6
    }

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias CreateWithRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias MainConnectionIDFn = @convention(c) () -> CGSConnectionID
    private typealias CopySpacesForWindowsFn = @convention(c) (CGSConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyManagedDisplaySpacesFn = @convention(c) (CGSConnectionID) -> Unmanaged<CFArray>?
    private typealias SetSymbolicHotKeyEnabledFn = @convention(c) (Int32, Bool) -> CGError
    private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

    private static let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static func load<T>(_ name: String, from handle: UnsafeMutableRawPointer? = defaultHandle) -> T? {
        guard let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private static let getWindow: GetWindowFn? = load("_AXUIElementGetWindow")
    private static let createWithRemoteToken: CreateWithRemoteTokenFn? = load("_AXUIElementCreateWithRemoteToken")
    private static let mainConnectionID: MainConnectionIDFn? = load("CGSMainConnectionID")
    private static let copySpacesForWindows: CopySpacesForWindowsFn? = load("CGSCopySpacesForWindows")
    private static let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFn? = load("CGSCopyManagedDisplaySpaces")
    private static let setSymbolicHotKeyEnabled: SetSymbolicHotKeyEnabledFn? = load("CGSSetSymbolicHotKeyEnabled")
    private static let getProcessForPID: GetProcessForPIDFn? = load("GetProcessForPID")
    private static let setFrontProcess: SetFrontProcessFn? = load("_SLPSSetFrontProcessWithOptions", from: skyLight)
    private static let postEventRecord: PostEventRecordFn? = load("SLPSPostEventRecordTo", from: skyLight)

    private static let connection: CGSConnectionID? = mainConnectionID?()

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let getWindow, getWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// The accessibility API only lists the windows on the current Space: windows on other Spaces
    /// are found by building the element tokens directly and probing the possible element IDs.
    static func windowElements(pid: pid_t, timeout: TimeInterval = 0.1, where isWindow: (AXUIElement) -> Bool) -> [AXUIElement] {
        guard let createWithRemoteToken else { return [] }
        var token = Data(count: 20)
        token.withUnsafeMutableBytes { buffer in
            buffer.storeBytes(of: pid, toByteOffset: 0, as: pid_t.self)
            buffer.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            buffer.storeBytes(of: Int32(0x636F_636F), toByteOffset: 8, as: Int32.self)
        }
        let deadline = Date().addingTimeInterval(timeout)
        var result: [AXUIElement] = []
        for elementID: UInt64 in 0..<1000 {
            token.withUnsafeMutableBytes { $0.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self) }
            if let element = createWithRemoteToken(token as CFData)?.takeRetainedValue(), isWindow(element) {
                result.append(element)
            }
            if Date() > deadline { break }
        }
        return result
    }

    static func spaces(of windowID: CGWindowID) -> [CGSSpaceID] {
        guard let connection, let copySpacesForWindows,
              let spaces = copySpacesForWindows(connection, 0x7, [windowID] as CFArray)?.takeRetainedValue() as? [NSNumber]
        else { return [] }
        return spaces.map(\.uint64Value)
    }

    static func spaceLayout() -> SpaceLayout {
        var layout = SpaceLayout()
        guard let connection, let copyManagedDisplaySpaces,
              let displays = copyManagedDisplaySpaces(connection)?.takeRetainedValue() as? [[String: Any]]
        else { return layout }
        for display in displays {
            if let current = display["Current Space"] as? [String: Any], let id = current["id64"] as? NSNumber {
                layout.current.insert(id.uint64Value)
            }
            let spaces = (display["Spaces"] as? [[String: Any]] ?? []).compactMap { ($0["id64"] as? NSNumber)?.uint64Value }
            layout.ordered += spaces
            layout.displays.append(spaces)
        }
        return layout
    }

    static func setSymbolicHotKey(_ hotKey: SymbolicHotKey, enabled: Bool) {
        _ = setSymbolicHotKeyEnabled?(hotKey.rawValue, enabled)
    }

    /// Brings the window to the front, switching to its Space if needed. Returns false if the APIs aren't available.
    /// Brings an app to the front without choosing one of its windows.
    static func makeFrontProcess(pid: pid_t) -> Bool {
        guard let getProcessForPID, let setFrontProcess else { return false }
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        return setFrontProcess(&psn, 0, userGenerated) == .success
    }

    static func makeFrontWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let getProcessForPID, let setFrontProcess, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        guard setFrontProcess(&psn, windowID, userGenerated) == .success else { return false }

        // Synthesized window server event that makes the window the key window of its app.
        var bytes = [UInt8](repeating: 0, count: 0xF8)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        withUnsafeBytes(of: windowID) { bytes.replaceSubrange(0x3C..<0x40, with: $0) }
        for index in 0x20..<0x30 {
            bytes[index] = 0xFF
        }
        bytes[0x08] = 0x01
        _ = postEventRecord(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEventRecord(&psn, &bytes)
        return true
    }
}
