import AppKit

/// A see-through window that covers one screen and lets the user drag a box.
final class SelectionWindow: NSWindow {
    init(screen: NSScreen, onSelect: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onSelect = onSelect
        view.onCancel = onCancel
        contentView = view
        initialFirstResponder = view
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?

    private var selection: CGRect? {
        guard let start = startPoint, let current = currentPoint else { return nil }
        return CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(start.x - current.x),
            height: abs(start.y - current.y)
        )
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        if let rect = selection, rect.width > 4, rect.height > 4 {
            onSelect?(rect)
        } else {
            startPoint = nil
            currentPoint = nil
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // A light dim over the screen; the chosen area stays fully clear.
        let dim = NSBezierPath(rect: bounds)
        let rect = selection.map { $0.integral }
        if let rect {
            dim.append(NSBezierPath(roundedRect: rect, xRadius: Self.corner, yRadius: Self.corner))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.25).setFill()
        dim.fill()

        guard let rect else { return }

        // A faint wash of the Mac's blue, so the chosen area reads as "selected".
        let shape = NSBezierPath(roundedRect: rect, xRadius: Self.corner, yRadius: Self.corner)
        NSColor.systemBlue.withAlphaComponent(0.08).setFill()
        shape.fill()

        // A thin light halo outside the blue edge, so it still shows on dark content.
        let halo = NSBezierPath(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5), xRadius: Self.corner + 1.5, yRadius: Self.corner + 1.5)
        halo.lineWidth = 1
        NSColor.white.withAlphaComponent(0.55).setStroke()
        halo.stroke()

        let edge = NSBezierPath(roundedRect: rect.insetBy(dx: -0.25, dy: -0.25), xRadius: Self.corner, yRadius: Self.corner)
        edge.lineWidth = 1.5
        NSColor.systemBlue.setStroke()
        edge.stroke()

        drawSizeLabel(for: rect)
    }

    private static let corner: CGFloat = 4

    /// A small pill with the size in points, just below and right of the pointer.
    private func drawSizeLabel(for rect: CGRect) {
        guard let pointer = currentPoint, rect.width > 24 || rect.height > 24 else { return }
        let text = NSAttributedString(
            string: "\(Int(rect.width)) × \(Int(rect.height))",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
        )
        let textSize = text.size()
        let pill = CGSize(width: ceil(textSize.width) + 14, height: ceil(textSize.height) + 6)
        var origin = CGPoint(x: pointer.x + 14, y: pointer.y - pill.height - 14)
        // Keep it on screen near the edges.
        if origin.x + pill.width > bounds.maxX - 6 { origin.x = pointer.x - pill.width - 14 }
        if origin.y < bounds.minY + 6 { origin.y = pointer.y + 14 }

        let frame = CGRect(origin: origin, size: pill)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: frame, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(at: CGPoint(x: frame.minX + 7, y: frame.minY + 3))
    }
}
