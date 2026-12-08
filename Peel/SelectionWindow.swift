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
        let point = convert(event.locationInWindow, from: nil)
        if let last = currentPoint { snipDistance += hypot(point.x - last.x, point.y - last.y) }
        currentPoint = point
        isMoving = true
        restTimer?.invalidate()
        // When the pointer stops, the blades settle open again.
        restTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isMoving = false
                self?.needsDisplay = true
            }
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        restTimer?.invalidate()
        if let rect = selection, rect.width > 4, rect.height > 4 {
            // One last snip: the blades close, then the capture goes ahead.
            snippedShut = true
            display()
            let select = onSelect
            DispatchQueue.main.asyncAfter(deadline: .now() + (Self.reduceMotion ? 0 : 0.09)) { select?(rect) }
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
            guard let rect else { drawScissors(); return }
            NSColor(white: 0.55, alpha: 0.22).setFill()
            rect.fill()
            let edge = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            NSColor(white: 1, alpha: 0.45).setStroke()
            edge.stroke()
            drawScissors()

        case .spotlight:
            // Everything dimmed except the box, with no outline.
            let dim = NSBezierPath(rect: bounds)
            if let rect {
                dim.append(NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6))
                dim.windingRule = .evenOdd
            }
            NSColor.black.withAlphaComponent(0.38).setFill()
            dim.fill()
            drawScissors()

        case .blueFrame:
            guard let rect else { return }
            let edge = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            edge.lineWidth = 2
            NSColor.systemBlue.setStroke()
            edge.stroke()
            drawScissors()
        }
    }

    // MARK: Scissors by the pointer

    private var snipDistance: CGFloat = 0
    private var isMoving = false
    private var snippedShut = false
    private var restTimer: Timer?
    private static let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    /// How far open the blades are, in degrees from the middle line.
    private var bladeAngle: CGFloat {
        let open: CGFloat = 26, shut: CGFloat = 6
        if snippedShut { return shut }
        guard isMoving, !Self.reduceMotion else { return open }
        // Open and close as the pointer travels: one snip about every 30 points.
        let wave = (1 + cos(snipDistance / 30 * 2 * .pi)) / 2
        return shut + (open - shut) * wave
    }

    /// Small scissors just below-right of the pointer: black, with a crisp white outline like the cursor.
    private func drawScissors() {
        guard let pointer = currentPoint ?? hoverPoint,
              let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2
        var pivot = CGPoint(x: pointer.x + 17, y: pointer.y - 17)
        if pivot.x + 12 > bounds.maxX { pivot.x = pointer.x - 17 }
        if pivot.y - 12 < bounds.minY { pivot.y = pointer.y + 17 }
        pivot = CGPoint(x: round(pivot.x * scale) / scale, y: round(pivot.y * scale) / scale)

        let angle = bladeAngle * .pi / 180
        let path = CGMutablePath()
        let bladeLength: CGFloat = 11, ringDistance: CGFloat = 6.5, ringRadius: CGFloat = 2.9
        for side in [CGFloat(1), -1] {
            // Each blade runs from its tip, through the pivot, to the ring on the other side.
            let a = side * angle
            let tip = CGPoint(x: pivot.x + bladeLength * cos(a), y: pivot.y + bladeLength * sin(a))
            // The rings move less than the blades, so they never merge into a blob when shut.
            let r = side * (angle * 0.5 + 18 * .pi / 180)
            let ring = CGPoint(x: pivot.x - ringDistance * cos(r), y: pivot.y - ringDistance * sin(r))
            let ringEdge = CGPoint(x: ring.x + ringRadius * cos(r), y: ring.y + ringRadius * sin(r))
            path.move(to: ringEdge)
            path.addLine(to: tip)
            path.addEllipse(in: CGRect(x: ring.x - ringRadius, y: ring.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2))
        }

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(path)
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(3.6)
        context.strokePath()
        context.addPath(path)
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.6)
        context.strokePath()
        context.restoreGState()
    }
}
