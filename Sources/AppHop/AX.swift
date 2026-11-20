import AppKit

enum AX {
    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func title(of element: AXUIElement) -> String {
        copy(element, kAXTitleAttribute) as? String ?? ""
    }

    static func isMinimized(_ element: AXUIElement) -> Bool {
        copy(element, kAXMinimizedAttribute) as? Bool ?? false
    }

    static func windows(of app: AXUIElement) -> [AXUIElement] {
        copy(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }

    static func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        element(copy(app, kAXFocusedWindowAttribute))
    }

    /// Standard windows and dialogs: excludes panels, popovers, sheets, tooltips and the like.
    static func isSwitchableWindow(_ element: AXUIElement) -> Bool {
        guard let subrole = copy(element, kAXSubroleAttribute) as? String else { return false }
        return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }

    static func setMinimized(_ element: AXUIElement, _ minimized: Bool) {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, minimized as CFBoolean)
    }

    static func raise(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    static func close(_ element: AXUIElement) {
        if let button = self.element(copy(element, kAXCloseButtonAttribute)) {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }
}
