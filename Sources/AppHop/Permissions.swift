import AppKit
import ScreenCaptureKit

enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }

    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    /// macOS adds the app to the Screen Recording list only once it actually tries to use ScreenCaptureKit.
    static func requestScreenRecording() {
        guard !CGRequestScreenCaptureAccess() else { return }
        Task {
            _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
    }

    /// macOS asks with its own dialog only the first time: if none shows up, System Settings opens instead.
    @MainActor
    static func grantAccessibility() {
        requestAccessibility()
        openSettingsUnlessPrompted("Privacy_Accessibility")
    }

    @MainActor
    static func grantScreenRecording() {
        requestScreenRecording()
        openSettingsUnlessPrompted("Privacy_ScreenCapture")
    }

    @MainActor
    private static func openSettingsUnlessPrompted(_ pane: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard !isSystemPromptShown else { return }
            open("x-apple.systempreferences:com.apple.preference.security?\(pane)")
        }
    }

    /// The permission dialogs belong to universalAccessAuthWarn, which doesn't take the focus away from AppHop.
    private static var isSystemPromptShown: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowOwnerName as String] as? String == "universalAccessAuthWarn" }
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) {
            NSWorkspace.shared.open(url)
        }
    }
}
