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

    /// Stops the crab's timers and gives up the custom cursor.
    func tearDown() {
        (contentView as? SelectionView)?.tearDown()
        contentView?.discardCursorRects()
    }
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
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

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
        scheduleBlink()
        if let window, bounds.contains(window.mouseLocationOutsideOfEventStream) {
            hoverPoint = window.mouseLocationOutsideOfEventStream
        }
    }

    override func cursorUpdate(with event: NSEvent) { cursor.set() }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let last = hoverPoint { walk(by: hypot(point.x - last.x, point.y - last.y)) }
        hoverPoint = point
        cursor.set()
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
        if lastDragPoint == nil { lastDragPoint = currentPoint }
        if let last = currentPoint {
            snipDistance += hypot(point.x - last.x, point.y - last.y)
            walk(by: hypot(point.x - last.x, point.y - last.y))
        }
        currentPoint = point
        // The crab snips as you drag (claw shut every other ~14 points) and watches where you're going.
        if !CrabCursor.reduceMotion, let last = lastDragPoint {
            clawOpen = Int(snipDistance / 14) % 2 == 0
            gaze = CrabCursor.eyes(lookingAlong: point.x - last.x, -(point.y - last.y))
            updateCursor()
            restTimer?.invalidate()
            restTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.clawOpen = true
                    self?.gaze = CrabCursor.restingEyes
                    self?.updateCursor()
                }
            }
        }
        lastDragPoint = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        restTimer?.invalidate()
        if let rect = selection, rect.width > 4, rect.height > 4 {
            // One last snip, then the capture goes ahead.
            clawOpen = false
            gaze = .happy
            isBlinking = false
            updateCursor()
            let select = onSelect
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { select?(rect) }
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
            guard let rect else { return }
            NSColor(white: 0.55, alpha: 0.22).setFill()
            rect.fill()
            let edge = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            NSColor(white: 1, alpha: 0.45).setStroke()
            edge.stroke()

        case .spotlight:
            // Everything dimmed except the box, with no outline.
            let dim = NSBezierPath(rect: bounds)
            if let rect {
                dim.append(NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6))
                dim.windingRule = .evenOdd
            }
            NSColor.black.withAlphaComponent(0.38).setFill()
            dim.fill()

        case .blueFrame:
            guard let rect else { return }
            let edge = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            edge.lineWidth = 2
            NSColor.systemBlue.setStroke()
            edge.stroke()
        }
    }

    // MARK: The crab cursor

    private var cursor = CrabCursor.cursor(clawOpen: true, eyes: CrabCursor.restingEyes)
    private var clawOpen = true
    private var gaze = CrabCursor.restingEyes
    private var isBlinking = false
    private var snipDistance: CGFloat = 0
    private var lastDragPoint: CGPoint?
    private var restTimer: Timer?
    private var blinkTimer: Timer?
    private var step = 0
    private var walkDistance: CGFloat = 0
    private var standTimer: Timer?

    /// The legs scuttle as the pointer moves: a step every ~9 points, standing again once it stops.
    private func walk(by distance: CGFloat) {
        guard !CrabCursor.reduceMotion, distance > 0 else { return }
        walkDistance += distance
        step = Int(walkDistance / 9) % 2 + 1
        updateCursor()
        standTimer?.invalidate()
        standTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.step = 0
                self?.updateCursor()
            }
        }
    }

    func tearDown() {
        [restTimer, standTimer, blinkTimer].forEach { $0?.invalidate() }
        restTimer = nil; standTimer = nil; blinkTimer = nil
        trackingAreas.forEach(removeTrackingArea)
    }

    private func updateCursor() {
        let eyes = isBlinking && gaze != .happy ? .blink : gaze
        let new = CrabCursor.cursor(clawOpen: clawOpen, eyes: eyes, step: step)
        guard new !== cursor else { return }
        cursor = new
        if window?.isVisible == true { new.set() }
    }

    /// Every few seconds the crab blinks. Stops by itself once the capture is over.
    private func scheduleBlink() {
        guard !CrabCursor.reduceMotion else { return }
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: .random(in: 2.5...4.5), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true else { return }
                self.isBlinking = true
                self.updateCursor()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
                    guard let self else { return }
                    self.isBlinking = false
                    self.updateCursor()
                    self.scheduleBlink()
                }
            }
        }
    }
}

