// Generates Resources/DmgBackground.tiff: swift scripts/make-dmg-background.swift
import AppKit

let width: CGFloat = 540
let height: CGFloat = 360

func render(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(width * scale),
        pixelsHigh: Int(height * scale),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    NSGradient(starting: NSColor(white: 0.97, alpha: 1), ending: NSColor(white: 0.90, alpha: 1))!
        .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    // Points from the app (right) to Applications (left), matching the icon positions in make-dmg.sh.
    let y = height - 170
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 318, y: y))
    arrow.line(to: NSPoint(x: 228, y: y))
    arrow.move(to: NSPoint(x: 242, y: y + 13))
    arrow.line(to: NSPoint(x: 226, y: y))
    arrow.line(to: NSPoint(x: 242, y: y - 13))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor(white: 0, alpha: 0.28).setStroke()
    arrow.stroke()

    let text = "Drag AppHop to Applications" as NSString
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium),
        .foregroundColor: NSColor(white: 0, alpha: 0.5),
    ]
    let size = text.size(withAttributes: attributes)
    text.draw(at: NSPoint(x: (width - size.width) / 2, y: height - 62), withAttributes: attributes)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let image = NSImage(size: NSSize(width: width, height: height))
image.addRepresentation(render(scale: 1))
image.addRepresentation(render(scale: 2))
try! image.tiffRepresentation(using: .lzw, factor: 0)!
    .write(to: URL(fileURLWithPath: "Resources/DmgBackground.tiff"))
