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
        acceptsMouseMovedEvents = true
        // A see-through window normally lets clicks fall through to the apps below.
        // This one must catch the drag even though it draws nothing until then.
        ignoresMouseEvents = false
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

    /// Where the pointer is before dragging, to show its position like ⇧⌘4 does.
    private var hoverPoint: CGPoint?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window, bounds.contains(window.mouseLocationOutsideOfEventStream) {
            hoverPoint = window.mouseLocationOutsideOfEventStream
        }
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        hoverPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hoverPoint = nil
        needsDisplay = true
    }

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

    /// How the box looks while dragging. Switch here to try another look.
    enum Style { case screenshot, spotlight, blueFrame }
    static let style: Style = .screenshot

    override func draw(_ dirtyRect: NSRect) {
        let rect = selection.map { $0.integral }
        // Practically invisible, but enough that every pixel belongs to this window.
        NSColor(white: 0, alpha: 0.004).setFill()
        bounds.fill()
        switch Self.style {
        case .screenshot:
            // Like macOS's own ⇧⌘4: the screen isn't dimmed, just a soft grey box.
            guard let rect else { drawPointerPosition(); return }
            NSColor(white: 0.55, alpha: 0.22).setFill()
            rect.fill()
            let edge = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            NSColor(white: 1, alpha: 0.45).setStroke()
            edge.stroke()
            drawSizeLabel(for: rect)

        case .spotlight:
            // Everything dimmed except the box, with no outline.
            let dim = NSBezierPath(rect: bounds)
            if let rect {
                dim.append(NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6))
                dim.windingRule = .evenOdd
            }
            NSColor.black.withAlphaComponent(0.38).setFill()
            dim.fill()
            if let rect { drawSizeLabel(for: rect) }

        case .blueFrame:
            guard let rect else { return }
            let edge = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            edge.lineWidth = 2
            NSColor.systemBlue.setStroke()
            edge.stroke()
            drawSizeLabel(for: rect)
        }
    }

    /// Before dragging: the pointer's position in small white numbers, so it's clear capture is on.
    private func drawPointerPosition() {
        guard let point = hoverPoint else { return }
        drawReadout("\(Int(point.x))  \(Int(bounds.height - point.y))", at: point)
    }

    /// The size in points, small and light just below-right of the pointer, like ⇧⌘4.
    private func drawSizeLabel(for rect: CGRect) {
        guard let pointer = currentPoint, rect.width > 24 || rect.height > 24 else { return }
        drawReadout("\(Int(rect.width)) × \(Int(rect.height))", at: pointer)
    }

    /// Black numbers with a white outline, like the crosshair cursor itself.
    private func drawReadout(_ string: String, at pointer: CGPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let outline = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            .font: font, .kern: 0.3, .foregroundColor: NSColor.white, .strokeColor: NSColor.white,
        ]))
        let fill = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            .font: font, .kern: 0.3, .foregroundColor: NSColor.black,
        ]))

        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(fill, &ascent, &descent, nil))
        let height = ascent + descent
        var origin = CGPoint(x: pointer.x + 12, y: pointer.y - height - 12)
        if origin.x + width > bounds.maxX - 4 { origin.x = pointer.x - width - 12 }
        if origin.y < bounds.minY + 4 { origin.y = pointer.y + 12 }
        // Snap to whole pixels so it stays sharp on non-Retina screens too.
        let scale = window?.backingScaleFactor ?? 2
        let baseline = CGPoint(x: round(origin.x * scale) / scale, y: round((origin.y + descent) * scale) / scale)

        context.saveGState()
        // A crisp, even white outline (about 1pt outside each glyph), round joins, no blur.
        context.setTextDrawingMode(.fillStroke)
        context.setLineWidth(2.5)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.textPosition = baseline
        CTLineDraw(outline, context)
        context.restoreGState()

        context.saveGState()
        context.setTextDrawingMode(.fill)
        context.textPosition = baseline
        CTLineDraw(fill, context)
        context.restoreGState()
    }
}
