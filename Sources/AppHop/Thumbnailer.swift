import AppKit
import ScreenCaptureKit

@MainActor
final class Thumbnailer {
    private var cache: [CGWindowID: NSImage] = [:]
    private var capturedAt: [CGWindowID: Date] = [:]
    private var generation = 0

    func image(for id: CGWindowID) -> NSImage? {
        cache[id]
    }

    /// Captures the windows in the background and reports each image as soon as it's ready.
    /// Windows that can't be captured (minimized, for example) keep their last image.
    func capture(_ ids: [CGWindowID], skipping skipped: Set<CGWindowID> = [], width: CGFloat, onImage: @escaping (CGWindowID, NSImage) -> Void) {
        let wanted = Set(ids)
        cache = cache.filter { wanted.contains($0.key) }
        capturedAt = capturedAt.filter { wanted.contains($0.key) }
        generation += 1
        start(ids.filter { !skipped.contains($0) }, width: width, onImage: onImage)
    }

    /// Captures some windows again, keeping the other images.
    func recapture(_ ids: [CGWindowID], width: CGFloat, onImage: @escaping (CGWindowID, NSImage) -> Void) {
        start(ids, width: width, onImage: onImage)
    }

    /// An image taken while the window was being minimized is distorted by the animation.
    func discardRecent(_ id: CGWindowID) {
        guard let date = capturedAt[id], Date().timeIntervalSince(date) < 1 else { return }
        cache[id] = nil
        capturedAt[id] = nil
    }

    private func start(_ ids: [CGWindowID], width: CGFloat, onImage: @escaping (CGWindowID, NSImage) -> Void) {
        guard Permissions.screenRecording, !ids.isEmpty else { return }
        let current = generation
        let pixelWidth = width * (NSScreen.screens.map(\.backingScaleFactor).max() ?? 2)
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
            let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for id in ids {
                    guard let window = windows[id], window.frame.width > 1, window.frame.height > 1 else { continue }
                    group.addTask { (id, try? await Self.capture(window, pixelWidth: pixelWidth)) }
                }
                for await (id, image) in group {
                    guard let image else { continue }
                    let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    self.cache[id] = thumbnail
                    self.capturedAt[id] = Date()
                    if self.generation == current {
                        onImage(id, thumbnail)
                    }
                }
            }
        }
    }

    private nonisolated static func capture(_ window: SCWindow, pixelWidth: CGFloat) async throws -> CGImage {
        let frame = window.frame
        let width = min(frame.width * 2, pixelWidth)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(width)
        configuration.height = Int(width * frame.height / frame.width)
        configuration.scalesToFit = true
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
