import AppKit

private struct Metrics {
    let style: SwitcherStyle
    let cellSize: NSSize
    let thumbnailSize: NSSize
    let iconSize: CGFloat
    let spacing: CGFloat = 6
    let padding: CGFloat = 14
    let inset: CGFloat = 8
    let headerHeight: CGFloat = 32

    init(style: SwitcherStyle, size: SwitcherSize) {
        self.style = style
        switch style {
        case .thumbnails:
            let width = size.thumbnailWidth
            thumbnailSize = NSSize(width: width, height: (width * 0.625).rounded())
            iconSize = 32
            cellSize = NSSize(width: width + inset * 2, height: inset + headerHeight + 6 + thumbnailSize.height + inset)
        case .icons:
            iconSize = size.iconSize
            thumbnailSize = .zero
            cellSize = NSSize(width: iconSize + 40, height: inset + iconSize + 6 + 16 + inset)
        }
    }
}

enum SwitcherCellAction {
    case close, minimize, quit
}

/// Floating panel that shows the windows without taking the focus from the frontmost app.
@MainActor
final class SwitcherPanel {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    var onAction: ((Int, SwitcherCellAction) -> Void)?

    private let panel: NSPanel
    private let background = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let grid = GridView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var cells: [ItemCell] = []
    private var metrics = Metrics(style: .thumbnails, size: .medium)
    private(set) var columns = 1

    /// Keeps the grid compact on wide screens.
    private static let maxContentWidth: CGFloat = 1300

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.animationBehavior = .none

        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 18)
        panel.contentView = background

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = grid
        background.addSubview(scrollView)

        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingMiddle
        background.addSubview(titleLabel)

        grid.onHover = { [weak self] index in self?.onHover?(index) }
        grid.onClick = { [weak self] index in self?.onClick?(index) }
        grid.onAction = { [weak self] index, action in self?.onAction?(index, action) }
    }

    func show(
        _ items: [SwitcherItem], selection: Int, style: SwitcherStyle, size: SwitcherSize, showNumbers: Bool,
        thumbnail: (CGWindowID) -> NSImage?
    ) {
        metrics = Metrics(style: style, size: size)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame

        let cell = metrics.cellSize
        let spacing = metrics.spacing
        let padding = metrics.padding
        let maxWidth = min(Self.maxContentWidth, visible.width * 0.9 - padding * 2)
        columns = max(1, min(items.count, Int((maxWidth + spacing) / (cell.width + spacing))))
        let rows = (items.count + columns - 1) / columns
        let contentWidth = CGFloat(columns) * cell.width + CGFloat(columns - 1) * spacing
        let contentHeight = CGFloat(rows) * cell.height + CGFloat(max(rows - 1, 0)) * spacing
        let titleHeight: CGFloat = style == .icons ? 26 : 0
        let maxHeight = visible.height * 0.85 - padding * 2 - titleHeight
        let visibleHeight = min(contentHeight, maxHeight)

        cells.forEach { $0.removeFromSuperview() }
        cells = items.enumerated().map { index, item in
            let row = index / columns
            let column = index % columns
            let inRow = min(columns, items.count - row * columns)
            let rowWidth = CGFloat(inRow) * cell.width + CGFloat(inRow - 1) * spacing
            let origin = NSPoint(
                x: (contentWidth - rowWidth) / 2 + CGFloat(column) * (cell.width + spacing),
                y: CGFloat(row) * (cell.height + spacing)
            )
            let view = ItemCell(
                frame: NSRect(origin: origin, size: cell), index: index, item: item,
                metrics: metrics, thumbnail: style == .thumbnails ? thumbnail(item.windowID) : nil,
                number: showNumbers && index < 9 ? index + 1 : nil
            )
            grid.addSubview(view)
            return view
        }
        grid.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight)

        let size = NSSize(width: contentWidth + padding * 2, height: visibleHeight + padding * 2 + titleHeight)
        scrollView.frame = NSRect(x: padding, y: padding + titleHeight, width: contentWidth, height: visibleHeight)
        titleLabel.frame = NSRect(x: padding, y: padding - 2, width: contentWidth, height: 20)
        titleLabel.isHidden = style != .icons

        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        panel.setFrame(NSRect(origin: origin, size: size).integral, display: false)
        select(selection, items: items)
        panel.orderFrontRegardless()
    }

    func select(_ index: Int, items: [SwitcherItem]) {
        for cell in cells {
            cell.isSelected = cell.index == index
        }
        if cells.indices.contains(index) {
            grid.scrollToVisible(cells[index].frame.insetBy(dx: 0, dy: -metrics.spacing))
        }
        if items.indices.contains(index) {
            let item = items[index]
            titleLabel.stringValue = item.title == item.appName ? item.appName : "\(item.appName) — \(item.title)"
        }
    }

    func setThumbnail(_ image: NSImage, for id: CGWindowID) {
        guard metrics.style == .thumbnails else { return }
        for cell in cells where cell.windowID == id {
            cell.setThumbnail(image)
        }
    }

    func hide() {
        panel.orderOut(nil)
        cells.forEach { $0.removeFromSuperview() }
        cells = []
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

private final class GridView: NSView {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    var onAction: ((Int, SwitcherCellAction) -> Void)?
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let hovered = cell(at: event)
        if let hovered { onHover?(hovered.index) }
        for case let cell as ItemCell in subviews {
            cell.hoveredAction = cell === hovered ? cell.action(at: point(of: event, in: cell)) : nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        for case let cell as ItemCell in subviews {
            cell.hoveredAction = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let cell = cell(at: event) else { return }
        if let action = cell.action(at: point(of: event, in: cell)) {
            onAction?(cell.index, action)
        } else {
            onClick?(cell.index)
        }
    }

    private func point(of event: NSEvent, in cell: ItemCell) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        return NSPoint(x: point.x - cell.frame.minX, y: point.y - cell.frame.minY)
    }

    private func cell(at event: NSEvent) -> ItemCell? {
        let point = convert(event.locationInWindow, from: nil)
        return subviews.lazy.compactMap { $0 as? ItemCell }.first { $0.frame.contains(point) }
    }
}

private final class ItemCell: NSView {
    let index: Int
    let windowID: CGWindowID
    private let metrics: Metrics
    private let icon: NSImage?
    private let thumbnailView = NSImageView()
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let badges = NSStackView()
    private let buttons: [(action: SwitcherCellAction, view: CellButton)]
    private var numberBadge: Badge?

    var isSelected = false {
        didSet {
            layer?.backgroundColor = isSelected ? NSColor.white.withAlphaComponent(0.2).cgColor : nil
            layer?.borderColor = isSelected ? NSColor.white.withAlphaComponent(0.25).cgColor : nil
            layer?.borderWidth = isSelected ? 1 : 0
            buttons.forEach { $0.view.isHidden = !isSelected }
            if !isSelected { hoveredAction = nil }
        }
    }

    var hoveredAction: SwitcherCellAction? {
        didSet {
            buttons.forEach { $0.view.isHighlighted = $0.action == hoveredAction }
        }
    }

    init(frame: NSRect, index: Int, item: SwitcherItem, metrics: Metrics, thumbnail: NSImage?, number: Int?) {
        self.index = index
        self.windowID = item.windowID
        self.metrics = metrics
        self.icon = item.app.icon
        var buttons: [(action: SwitcherCellAction, view: CellButton)] = item.isSystemAgent ? [] : [
            (.close, CellButton(.close, symbol: "xmark", tooltip: "Close")),
            (.minimize, item.isMinimized
                ? CellButton(.minimize, symbol: "plus", tooltip: "Restore")
                : CellButton(.minimize, symbol: "minus", tooltip: "Minimize")),
        ]
        if item.ownWindow == nil, !item.isSystemAgent {
            buttons.insert((.quit, CellButton(.quit, symbol: "power", tooltip: "Quit \(item.appName)")), at: 0)
        }
        self.buttons = buttons
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10

        iconView.image = icon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        label.lineBreakMode = .byTruncatingTail
        label.textColor = .labelColor
        badges.orientation = .horizontal
        badges.spacing = 3
        for badge in Self.badges(for: item) {
            badges.addArrangedSubview(badge)
        }
        ([thumbnailView, iconView, label, badges] + buttons.map(\.view)).forEach(addSubview)
        if let number {
            let badge = Badge(text: "\(number)", tooltip: "Press \(number)", subtle: true)
            numberBadge = badge
            addSubview(badge)
        }
        buttons.forEach { $0.view.isHidden = true }

        let inset = metrics.inset
        switch metrics.style {
        case .thumbnails:
            iconView.frame = NSRect(x: inset - 2, y: inset, width: metrics.iconSize, height: metrics.iconSize)
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.stringValue = item.title
            label.frame = NSRect(x: inset + metrics.iconSize + 4, y: inset + 7, width: frame.width - inset * 2 - metrics.iconSize - 4, height: 18)
            thumbnailView.imageScaling = .scaleAxesIndependently
            thumbnailView.wantsLayer = true
            thumbnailView.layer?.cornerRadius = 5
            thumbnailView.layer?.masksToBounds = true
            setThumbnail(thumbnail)
        case .icons:
            iconView.frame = NSRect(x: (frame.width - metrics.iconSize) / 2, y: inset, width: metrics.iconSize, height: metrics.iconSize)
            label.font = .systemFont(ofSize: 11)
            label.alignment = .center
            label.stringValue = item.appName
            label.frame = NSRect(x: 4, y: inset + metrics.iconSize + 4, width: frame.width - 8, height: 16)
            thumbnailView.isHidden = true
        }
        layoutBadges()
        layoutButtons()
        layoutNumber()
    }

    required init?(coder: NSCoder) { nil }

    func action(at point: NSPoint) -> SwitcherCellAction? {
        guard isSelected else { return nil }
        return buttons.first { $0.view.frame.insetBy(dx: -2, dy: -2).contains(point) }?.action
    }

    private func layoutNumber() {
        guard let numberBadge else { return }
        let size = numberBadge.fittingSize
        let origin = metrics.style == .thumbnails
            ? NSPoint(x: thumbnailArea.maxX - size.width - 4, y: thumbnailArea.maxY - size.height - 4)
            : NSPoint(x: iconView.frame.maxX - size.width + 6, y: iconView.frame.maxY - size.height + 2)
        numberBadge.frame = NSRect(origin: origin, size: size)
    }

    private func layoutButtons() {
        let origin = metrics.style == .thumbnails
            ? NSPoint(x: thumbnailArea.minX + 4, y: thumbnailArea.minY + 4)
            : NSPoint(x: 4, y: 4)
        let side = CellButton.side
        for (offset, button) in buttons.enumerated() {
            button.view.frame = NSRect(x: origin.x + CGFloat(offset) * (side + 6), y: origin.y, width: side, height: side)
        }
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var thumbnailArea: NSRect {
        NSRect(
            x: metrics.inset, y: metrics.inset + metrics.headerHeight + 6,
            width: metrics.thumbnailSize.width, height: metrics.thumbnailSize.height
        )
    }

    func setThumbnail(_ image: NSImage?) {
        let area = thumbnailArea
        if let image, image.size.width > 0, image.size.height > 0 {
            let scale = min(area.width / image.size.width, area.height / image.size.height)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            thumbnailView.image = image
            thumbnailView.frame = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height).integral
            thumbnailView.layer?.backgroundColor = nil
        } else {
            let side = min(64, area.height * 0.6)
            thumbnailView.image = icon
            thumbnailView.imageScaling = .scaleProportionallyUpOrDown
            thumbnailView.frame = NSRect(x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side)
        }
        if image != nil {
            thumbnailView.imageScaling = .scaleAxesIndependently
        }
        layoutBadges()
    }

    private func layoutBadges() {
        let size = badges.fittingSize
        let anchor: NSPoint
        switch metrics.style {
        case .thumbnails:
            let area = thumbnailArea
            anchor = NSPoint(x: area.maxX - size.width - 4, y: area.minY + 4)
        case .icons:
            anchor = NSPoint(x: iconView.frame.maxX - size.width + 6, y: iconView.frame.minY - 2)
        }
        badges.frame = NSRect(origin: anchor, size: size)
    }

    private static func badges(for item: SwitcherItem) -> [NSView] {
        var result: [NSView] = []
        if let space = item.spaceNumber {
            result.append(Badge(text: "\(space)", tooltip: "Desktop \(space)"))
        }
        if item.isMinimized {
            result.append(Badge(symbol: "minus", tooltip: "Minimized"))
        }
        if item.isHidden {
            result.append(Badge(symbol: "eye.slash", tooltip: "Hidden"))
        }
        return result
    }
}

private final class CellButton: NSView {
    static let side: CGFloat = 16
    private let image = NSImageView()
    private let fill: NSColor
    private let hoverFill: NSColor

    init(_ action: SwitcherCellAction, symbol: String, tooltip: String) {
        let (fill, stroke, symbolColor): (NSColor, NSColor, NSColor) = switch action {
        case .quit: (
            NSColor(srgbRed: 0.74, green: 0.32, blue: 1, alpha: 1),
            NSColor(srgbRed: 0.62, green: 0.23, blue: 0.88, alpha: 1),
            NSColor(srgbRed: 0.25, green: 0, blue: 0.4, alpha: 1)
        )
        case .close: (
            NSColor(srgbRed: 1, green: 0.373, blue: 0.337, alpha: 1),
            NSColor(srgbRed: 0.886, green: 0.243, blue: 0.216, alpha: 1),
            NSColor(srgbRed: 0.302, green: 0, blue: 0, alpha: 1)
        )
        case .minimize: (
            NSColor(srgbRed: 1, green: 0.741, blue: 0.180, alpha: 1),
            NSColor(srgbRed: 0.875, green: 0.616, blue: 0.094, alpha: 1),
            NSColor(srgbRed: 0.600, green: 0.345, blue: 0.004, alpha: 1)
        )
        }
        self.fill = fill
        hoverFill = fill.blended(withFraction: 0.25, of: .black) ?? fill
        super.init(frame: .zero)
        toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = Self.side / 2
        layer?.borderColor = stroke.cgColor
        layer?.borderWidth = 0.5
        image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        image.symbolConfiguration = .init(pointSize: 8, weight: .bold)
        image.contentTintColor = symbolColor
        image.frame = NSRect(x: 0, y: 0, width: Self.side, height: Self.side)
        image.imageAlignment = .alignCenter
        addSubview(image)
        updateAppearance()
    }

    var isHighlighted = false {
        didSet {
            if isHighlighted != oldValue { updateAppearance() }
        }
    }

    private func updateAppearance() {
        layer?.backgroundColor = (isHighlighted ? hoverFill : fill).cgColor
    }

    required init?(coder: NSCoder) { nil }
}

private final class Badge: NSView {
    private let content: NSView
    private let subtle: Bool

    init(text: String? = nil, symbol: String? = nil, tooltip: String, subtle: Bool = false) {
        self.subtle = subtle
        if let symbol {
            let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage())
            image.symbolConfiguration = .init(pointSize: 10, weight: .bold)
            image.contentTintColor = .white
            content = image
        } else {
            let label = NSTextField(labelWithString: text ?? "")
            label.font = .monospacedDigitSystemFont(ofSize: subtle ? 10 : 11, weight: subtle ? .semibold : .bold)
            label.textColor = subtle ? .white.withAlphaComponent(0.7) : .white
            content = label
        }
        super.init(frame: .zero)
        toolTip = tooltip
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(subtle ? 0.3 : 0.65).cgColor
        layer?.cornerRadius = subtle ? 4 : 5
        addSubview(content)
    }

    required init?(coder: NSCoder) { nil }

    override var fittingSize: NSSize {
        let size = content.fittingSize
        let side: CGFloat = subtle ? 15 : 18
        return NSSize(width: max(size.width + (subtle ? 6 : 8), side), height: side)
    }

    override var intrinsicContentSize: NSSize { fittingSize }

    override func layout() {
        super.layout()
        let size = content.fittingSize
        content.frame = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
}
