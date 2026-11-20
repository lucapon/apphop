// Generates Resources/AppIcon.icns: swift scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func rounded(_ rect: NSRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func drawIcon() {
    let squircle = rounded(NSRect(x: 100, y: 100, width: 824, height: 824), 185)
    NSGradient(starting: color(0x2C2C2E), ending: color(0x0E0E10))!.draw(in: squircle, angle: -90)

    let glyph = NSRect(x: 240, y: 334, width: 544, height: 348)
    let scale: CGFloat = 1.18
    let transform = NSAffineTransform()
    transform.translateX(by: 512, yBy: 512)
    transform.scale(by: scale)
    transform.translateX(by: -glyph.midX, yBy: -glyph.midY)
    transform.concat()
    drawCards(ink: .white)
}

/// Same shape as CardsIcon.draw(ink:) in Sources/AppHop/CardsIcon.swift (menu bar icon): keep the two in sync.
func drawCards(ink: NSColor) {
    let context = NSGraphicsContext.current!.cgContext
    let card = NSRect(x: 344, y: 380, width: 380, height: 280)
    let pivot = NSPoint(x: 534, y: 210)

    func rotation(_ angle: CGFloat) -> NSAffineTransform {
        let transform = NSAffineTransform()
        transform.translateX(by: pivot.x, yBy: pivot.y)
        transform.rotate(byDegrees: angle)
        transform.translateX(by: -pivot.x, yBy: -pivot.y)
        return transform
    }
    func cardPath(_ angle: CGFloat, outset: CGFloat = 0) -> NSBezierPath {
        let path = rounded(card.insetBy(dx: -outset, dy: -outset), outset < 0 ? 30 : 54 + outset)
        path.transform(using: rotation(angle) as AffineTransform)
        return path
    }
    func knockOut(_ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSColor.black.setFill()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    context.beginTransparencyLayer(auxiliaryInfo: nil)
    let layers: [(alpha: CGFloat, angle: CGFloat)] = [(0.25, 16), (0.55, 4), (1, -9)]
    for (index, layer) in layers.enumerated() {
        if index > 0 { knockOut { cardPath(layer.angle, outset: 24).fill() } }
        ink.withAlphaComponent(layer.alpha).setFill()
        cardPath(layer.angle).fill()
    }
    knockOut { cardPath(-9, outset: -52).fill() }
    ink.setFill()
    NSGraphicsContext.saveGraphicsState()
    rotation(-9).concat()
    for index in 0..<3 {
        NSBezierPath(ovalIn: NSRect(x: card.minX + 74 + CGFloat(index) * 44, y: card.maxY - 106, width: 32, height: 32)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    context.endTransparencyLayer()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try png(size: 1024).write(to: root.appendingPathComponent("Resources/AppIcon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(iconutil.terminationStatus == 0 ? "Created Resources/AppIcon.icns" : "iconutil failed")
