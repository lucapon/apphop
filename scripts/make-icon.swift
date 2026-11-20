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

    let back = NSRect(x: 230, y: 400, width: 400, height: 300)
    let front = NSRect(x: 394, y: 270, width: 400, height: 300)

    let backPath = rounded(back, 44)
    color(0xFFFFFF, 0.35).setStroke()
    backPath.lineWidth = 36
    backPath.stroke()

    color(0x0E0E10).setFill()
    rounded(front.insetBy(dx: -28, dy: -28), 66).fill()
    color(0xFFFFFF).setFill()
    rounded(front, 44).fill()
    color(0x1C1C1E).setFill()
    for index in 0..<3 {
        NSBezierPath(ovalIn: NSRect(x: front.minX + 36 + CGFloat(index) * 44, y: front.maxY - 58, width: 26, height: 26)).fill()
    }

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 300, y: 330))
    arrow.curve(to: NSPoint(x: 330, y: 205), controlPoint1: NSPoint(x: 250, y: 280), controlPoint2: NSPoint(x: 260, y: 220))
    arrow.lineWidth = 34
    arrow.lineCapStyle = .round
    color(0x0A84FF).setStroke()
    arrow.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 380, y: 195))
    head.line(to: NSPoint(x: 312, y: 160))
    head.line(to: NSPoint(x: 318, y: 245))
    head.close()
    color(0x0A84FF).setFill()
    head.fill()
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
