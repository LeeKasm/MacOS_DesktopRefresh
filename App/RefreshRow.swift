import AppKit

// 附加行不激活应用，原生菜单的交互仍由访达处理。
final class RefreshRow: NSButton {
    private var hover = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { resetHover() }
    func resetHover() { hover = false; needsDisplay = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { performClick(nil) }
    override func draw(_ dirtyRect: NSRect) {
        if hover {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 2), xRadius: 7, yRadius: 7).fill()
        }
        let color: NSColor = hover ? .selectedMenuItemTextColor : .labelColor
        let font = NSFont.menuFont(ofSize: 0)
        let label = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
        label.draw(at: NSPoint(x: 31, y: round((bounds.height - label.size().height) / 2)))
        if let image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color])) {
            image.draw(in: NSRect(x: 10, y: (bounds.height - 15) / 2, width: 15, height: 15))
        }
    }
}
