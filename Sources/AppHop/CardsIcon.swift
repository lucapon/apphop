import AppKit

/// The cards glyph in the 1024×1024 icon space. scripts/make-icon.swift draws the same shape for the app icon.
enum CardsIcon {
    static let bounds = NSRect(x: 240, y: 334, width: 544, height: 348)

    static func draw(ink: NSColor) {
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
            let path = NSBezierPath(roundedRect: card.insetBy(dx: -outset, dy: -outset), xRadius: outset < 0 ? 30 : 54 + outset, yRadius: outset < 0 ? 30 : 54 + outset)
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
}
