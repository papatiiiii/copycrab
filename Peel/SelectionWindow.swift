import AppKit

/// A see-through window that covers one screen and lets the user drag a box.
final class SelectionWindow: NSWindow {
    /// `onSelect` gets the box, and whether ⇧ was held for one line.
    init(screen: NSScreen, onSelect: @escaping (CGRect, Bool) -> Void, onCancel: @escaping () -> Void) {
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
    var onSelect: ((CGRect, Bool) -> Void)?
    /// ⇧ held: the text comes out as one line. Shown by a little tag beside the crab.
    private var oneLine = false

    private func noteModifiers(_ flags: NSEvent.ModifierFlags) {
        let held = flags.contains(.shift)
        guard held != oneLine else { return }
        oneLine = held
        updateCursor()
        animateTag(show: held)
    }

    override func flagsChanged(with event: NSEvent) {
        noteModifiers(event.modifierFlags)
        super.flagsChanged(with: event)
    }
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
        guard window != nil else { return }
        scheduleBlink()
        if let window, bounds.contains(window.mouseLocationOutsideOfEventStream) {
            hoverPoint = window.mouseLocationOutsideOfEventStream
        }
        // Wait a beat, so the window is on screen before the first frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !self.finishing else { return }
            self.sayHello()
        }
    }

    override func cursorUpdate(with event: NSEvent) { cursor.set() }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        noteActivity()
        noteModifiers(event.modifierFlags)
        if oneLine { needsDisplay = true }
        if let last = hoverPoint {
            let dt = max(event.timestamp - lastMoveTime, 0.004)
            let distance = hypot(point.x - last.x, point.y - last.y)
            react(toSpeed: distance / dt, dx: point.x - last.x)
            walk(by: distance)
        }
        lastMoveTime = event.timestamp
        hoverPoint = point
        cursor.set()
    }

    override func mouseExited(with event: NSEvent) {
        hoverPoint = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        noteActivity()
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        noteActivity()
        noteModifiers(event.modifierFlags)
        if lastDragPoint == nil { lastDragPoint = currentPoint }
        if let last = currentPoint {
            snipDistance += hypot(point.x - last.x, point.y - last.y)
            walk(by: hypot(point.x - last.x, point.y - last.y))
        }
        currentPoint = point
        // The crab snips as you drag (claw shut every other ~14 points), eyes steady on its claw.
        if !CrabCursor.reduceMotion {
            clawOpen = Int(snipDistance / 14) % 2 == 0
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
            finishing = true
            stopIdle()
            clawOpen = false
            gaze = .happy
            isBlinking = false
            // One last snip, then the capture goes ahead (the crab shows up again in the notice).
            let select = onSelect
            let asOneLine = event.modifierFlags.contains(.shift)
            updateCursor()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { select?(rect, asOneLine) }
        } else {
            startPoint = nil
            currentPoint = nil
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) { cancel() }

    /// A quick sad face, then the capture is called off.
    private func cancel() {
        guard !finishing else { return }
        finishing = true
        stopIdle()
        if CrabCursor.reduceMotion { onCancel?(); return }
        let cancel = onCancel
        play([(Pose(clawOpen: false, eyes: .sad, mouth: .frown), 0.22)]) { cancel?() }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            cancel()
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
        defer { drawOneLineTag() }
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

    /// The "one-liner" sign's pop: 0 hidden … 1 shown (it overshoots a little on the way in).
    private var tagScale: CGFloat = 0
    private var tagAnimation: Timer?

    /// Springs the sign in when ⇧ goes down, shrinks it away when ⇧ comes up.
    private func animateTag(show: Bool) {
        tagAnimation?.invalidate()
        guard !CrabCursor.reduceMotion else { tagScale = show ? 1 : 0; needsDisplay = true; return }
        let start = ProcessInfo.processInfo.systemUptime, from = tagScale
        let duration = show ? 0.22 : 0.12
        tagAnimation = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let t = min((ProcessInfo.processInfo.systemUptime - start) / duration, 1)
                if show {
                    // Ease out with a small overshoot ("back" curve).
                    let c1 = 1.9, c3 = c1 + 1, x = t - 1
                    self.tagScale = from + (1 - from) * CGFloat(1 + c3 * x * x * x + c1 * x * x)
                } else {
                    self.tagScale = from * CGFloat(1 - t * t)
                }
                self.needsDisplay = true
                if t >= 1 { timer.invalidate() }
            }
        }
    }

    /// A tiny dark "one-liner" sign on a stick, like a little protest placard. The stick rises from the crab's
    /// small claw; the cursor is drawn on top of this window, so the claw grips the stick in front of it.
    private func drawOneLineTag() {
        guard tagScale > 0.01, let point = currentPoint ?? hoverPoint else { return }
        let text = "one-liner" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        let textSize = text.size(withAttributes: attributes)
        let scale = window?.backingScaleFactor ?? 1
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        // The little claw sits ~22 pt right of and ~10 pt below the aim point.
        let claw = NSPoint(x: snap(point.x + 22), y: snap(point.y - 10))
        let size = NSSize(width: snap(textSize.width + 10), height: snap(textSize.height + 4))
        let pill = NSRect(x: snap(claw.x - 7), y: snap(claw.y + 11), width: size.width, height: size.height)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        // Rises out of the claw with a bounce, and wobbles a touch as the crab walks.
        let transform = NSAffineTransform()
        transform.translateX(by: claw.x, yBy: claw.y)
        if !CrabCursor.reduceMotion { transform.rotate(byDegrees: sin(walkDistance / 14) * 1.5) }
        transform.scale(by: tagScale)
        transform.translateX(by: -claw.x, yBy: -claw.y)
        transform.concat()

        // The stick: dark, with a white edge so it shows on dark backgrounds too.
        let stick = NSBezierPath()
        stick.move(to: NSPoint(x: claw.x, y: claw.y - 6))   // pokes out below the fist too
        stick.line(to: NSPoint(x: claw.x, y: pill.midY))
        stick.lineCapStyle = .round
        stick.lineWidth = 4
        NSColor.white.setStroke()
        stick.stroke()
        stick.lineWidth = 2
        NSColor(white: 0.1, alpha: 1).setStroke()
        stick.stroke()

        let radius = pill.height / 2
        NSColor(white: 0.08, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: pill, xRadius: radius, yRadius: radius).fill()
        let border = NSBezierPath(roundedRect: pill.insetBy(dx: 0.25, dy: 0.25), xRadius: radius - 0.25, yRadius: radius - 0.25)
        border.lineWidth = 0.5
        NSColor(white: 1, alpha: 0.4).setStroke()
        border.stroke()
        text.draw(at: NSPoint(x: pill.minX + 5, y: pill.minY + 2), withAttributes: attributes)
    }

    // MARK: The crab cursor

    typealias Pose = CrabCursor.Pose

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
    private var lean = 0
    private var lastMoveTime: TimeInterval = 0
    /// Steps are this many points apart: shorter when scrambling, longer when tiptoeing.
    private var stride: CGFloat = 9
    /// Wide "whoa" eyes after a fast flick, until this time.
    private var whoaUntil: TimeInterval = 0
    /// A little act playing (hello, fidget, ta-da…): while set, it's what the cursor shows.
    private var act: Pose?
    private var actTimer: Timer?
    private var idleTimer: Timer?
    private var idleSince: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var isDozing = false
    private var finishing = false
    /// The bubble easter egg: roughly one capture out of 6.
    private let blowsBubble = Int.random(in: 1...6) == 1
    private var bubbleBlown = false

    private var mouseIsHere: Bool {
        guard let window else { return false }
        return NSMouseInRect(NSEvent.mouseLocation, window.frame, false)
    }

    /// What the crab looks like right now, from everything going on.
    private var pose: Pose {
        if let act { return act }
        // Holding ⇧, the crab squeezes its claws shut and squints, determined: one line.
        var pose = Pose(clawOpen: clawOpen && !oneLine, eyes: gaze, step: step, lean: lean)
        if oneLine, gaze != .happy { pose.eyes = .focused(dx: -1, dy: -1) }
        if gaze != .happy {
            if ProcessInfo.processInfo.systemUptime < whoaUntil {
                pose.eyes = .wide; pose.mouth = .open
            } else if let rect = selection, startPoint != nil {
                // Big catch: whoa. Tiny box: concentrating.
                let screenArea = max(bounds.width * bounds.height, 1)
                if rect.width * rect.height > screenArea * 0.35 {
                    pose.eyes = .wide; pose.mouth = .open
                } else if rect.width > 4, rect.height > 4, max(rect.width, rect.height) < 70 {
                    if case .look(let dx, let dy) = gaze { pose.eyes = .focused(dx: dx, dy: dy) }
                    pose.mouth = .flat
                }
            }
            if isBlinking, pose.eyes != .wide { pose.eyes = .blink }
        }
        return pose
    }

    private func updateCursor() {
        let new = CrabCursor.cursor(pose)
        guard new !== cursor else { return }
        cursor = new
        window?.invalidateCursorRects(for: self)
        // With several screens, only the overlay under the pointer drives the cursor.
        if window?.isVisible == true, mouseIsHere { new.set() }
    }

    /// Plays poses one after another, then goes back to normal (or runs `then`).
    private func play(_ frames: [(Pose, TimeInterval)], then: (() -> Void)? = nil) {
        actTimer?.invalidate()
        guard let (first, duration) = frames.first else {
            act = nil
            updateCursor()
            then?()
            return
        }
        act = first
        updateCursor()
        actTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.play(Array(frames.dropFirst()), then: then) }
        }
    }

    enum Hello: CaseIterable { case none, pop, peek, wink, clicks, wave }
    /// Never the same hello twice in a row.
    private static var lastHello: Hello?

    /// Hello! Often it just appears; otherwise one of a few short greetings, picked at random.
    private func sayHello() {
        guard !CrabCursor.reduceMotion, mouseIsHere else { scheduleIdle(); return }
        let weights: [(Hello, Int)] = [(.none, 8), (.pop, 3), (.peek, 3), (.wink, 3), (.clicks, 2), (.wave, 1)]
        let options = weights.filter { $0.0 == .none || $0.0 != Self.lastHello }
        var roll = Int.random(in: 0..<options.reduce(0) { $0 + $1.1 })
        let hello = options.first { roll -= $0.1; return roll < 0 }?.0 ?? .none
        if hello != .none { Self.lastHello = hello }
        let frames: [(Pose, TimeInterval)]
        switch hello {
        case .none: frames = []
        case .pop:    // crouched, then up
            frames = [(Pose(sitting: true), 0.12), (Pose(), 0.08)]
        case .peek:   // eyes shut, then wide open
            frames = [(Pose(eyes: .blink), 0.13), (Pose(eyes: .wide), 0.14)]
        case .wink:
            frames = [(Pose(eyes: .wink), 0.26)]
        case .clicks:
            frames = [(Pose(clawOpen: false), 0.07), (Pose(), 0.07), (Pose(clawOpen: false), 0.07), (Pose(), 0.05)]
        case .wave:
            frames = [(Pose(eyes: .wink, pawUp: true), 0.1), (Pose(eyes: .wink), 0.08), (Pose(eyes: .wink, pawUp: true), 0.1)]
        }
        play(frames) { [weak self] in self?.scheduleIdle() }
    }

    /// Any movement: stop fidgeting, wake up (startled) if dozing, and restart the idle clock.
    private func noteActivity() {
        guard !finishing else { return }
        idleSince = ProcessInfo.processInfo.systemUptime
        guard !CrabCursor.reduceMotion else { return }
        if isDozing {
            isDozing = false
            play([(Pose(eyes: .wide, mouth: .open), 0.3)])
        } else if act != nil, actTimer?.isValid == true {
            actTimer?.invalidate()
            act = nil
            updateCursor()
        }
        scheduleIdle()
    }

    private func stopIdle() {
        idleTimer?.invalidate(); idleTimer = nil
        isDozing = false
    }

    /// While the pointer rests: fidgets every couple of seconds, a yawn at ~6 s, dozing off at ~8 s.
    private func scheduleIdle() {
        guard !CrabCursor.reduceMotion, !finishing else { return }
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.idleTick() }
        }
    }

    private func idleTick() {
        guard !finishing, window?.isVisible == true, mouseIsHere, startPoint == nil else { scheduleIdle(); return }
        let idle = ProcessInfo.processInfo.systemUptime - idleSince
        if idle >= 7.5 {
            doze(frame: 0)
            return
        }
        if idle >= 5.5 {
            play([(Pose(eyes: .blink, mouth: .open), 0.6), (Pose(eyes: .sleepy), 0.4)])
        } else {
            fidget(second: idle >= 3.5)
        }
        scheduleIdle()
    }

    private func fidget(second: Bool) {
        if blowsBubble, !bubbleBlown {
            bubbleBlown = true
            play([(Pose(extra: .bubble(0)), 0.3), (Pose(extra: .bubble(1)), 0.3), (Pose(extra: .bubble(2)), 0.3)])
            return
        }
        switch Int.random(in: 0...2) {
        case 0:   // look around
            play([(Pose(eyes: .look(dx: -1, dy: 0)), 0.32), (Pose(eyes: .look(dx: 1, dy: 0)), 0.32), (Pose(eyes: .look(dx: 0, dy: 0)), 0.12)])
        case 1:   // click, click
            let shut = Pose(clawOpen: false), open = Pose()
            play([(shut, 0.08), (open, 0.09), (shut, 0.08), (open, 0.05)])
        default:  // little shuffle side to side
            play([(Pose(step: 1, lean: -1), 0.11), (Pose(step: 2), 0.11), (Pose(step: 1, lean: 1), 0.11), (Pose(step: 2), 0.11)])
        }
    }

    /// Asleep: sat down, tiny z's floating up, until the pointer moves (then it pops up, startled).
    private func doze(frame: Int) {
        guard !finishing, window?.isVisible == true else { return }
        isDozing = true
        act = Pose(eyes: .sleepy, mouth: .flat, extra: frame == 0 ? .none : .zzz(frame - 1), sitting: true)
        updateCursor()
        actTimer?.invalidate()
        actTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isDozing else { return }
                self.doze(frame: (frame + 1) % 4)
            }
        }
    }

    /// Fast flicks: wide eyes and scrambling legs. Slow moves: calm tiptoeing. Leans into sideways moves.
    private func react(toSpeed speed: CGFloat, dx: CGFloat) {
        guard !CrabCursor.reduceMotion else { return }
        if speed > 2400 { whoaUntil = ProcessInfo.processInfo.systemUptime + 0.3 }
        stride = speed > 1400 ? 6 : speed < 220 ? 14 : 9
        lean = speed > 350 && abs(dx) > 1.5 ? (dx > 0 ? 1 : -1) : 0
    }

    /// The legs scuttle as the pointer moves: a step every few points, standing again once it stops.
    private func walk(by distance: CGFloat) {
        guard !CrabCursor.reduceMotion, distance > 0 else { return }
        walkDistance += distance
        step = Int(walkDistance / stride) % 2 + 1
        updateCursor()
        standTimer?.invalidate()
        standTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.step = 0
                self?.lean = 0
                self?.updateCursor()
            }
        }
    }

    func tearDown() {
        finishing = true
        isDozing = false
        [restTimer, standTimer, blinkTimer, actTimer, idleTimer, tagAnimation].forEach { $0?.invalidate() }
        restTimer = nil; standTimer = nil; blinkTimer = nil; actTimer = nil; idleTimer = nil
        trackingAreas.forEach(removeTrackingArea)
    }

    /// Every few seconds the crab blinks. Stops by itself once the capture is over.
    private func scheduleBlink() {
        guard !CrabCursor.reduceMotion else { return }
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: .random(in: 2.5...4.5), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true, !self.finishing else { return }
                self.isBlinking = true
                self.updateCursor()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
                    guard let self, !self.finishing else { return }
                    self.isBlinking = false
                    self.updateCursor()
                    self.scheduleBlink()
                }
            }
        }
    }
}
