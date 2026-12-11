import AppKit

/// A see-through window that covers one screen and lets the user drag a box.
final class SelectionWindow: NSWindow {
    /// `onSelect` gets the box, and whether ⇧ was held for one line.
    init(screen: NSScreen, onSelect: @escaping (CGRect, Bool, Bool) -> Void, onCancel: @escaping () -> Void) {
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

    /// Sets the crab pointer now, if the pointer is over this screen (see SelectionView.showCursor).
    func showCursor() { (contentView as? SelectionView)?.showCursor() }

    /// Stops the crab's timers and gives up the custom cursor.
    func tearDown() {
        (contentView as? SelectionView)?.tearDown()
        contentView?.discardCursorRects()
    }
}

final class SelectionView: NSView {
    var onSelect: ((CGRect, Bool, Bool) -> Void)?
    /// ⇧ held: the text comes out as one line. The crab holds up a yellow "1" pennant.
    private var oneLine = false
    /// ⌥ held: pinching in secret, nothing kept. The crab wears a ninja mask.
    private var secret = false
    /// Collect mode is on: the crab carries its basket.
    private let collecting = Basket.shared.isCollecting

    private func noteModifiers(_ flags: NSEvent.ModifierFlags) {
        let shift = flags.contains(.shift), option = flags.contains(.option)
        guard shift != oneLine || option != secret else { return }
        oneLine = shift
        if option, !secret { glanceAround() }
        secret = option
        updateCursor()
    }

    /// The ninja's shifty glance left and right, as if checking nobody's watching. Once per capture.
    private var glanced = false
    private var glance: CrabCursor.Eyes?
    private var glanceTimers: [Timer] = []

    private func glanceAround() {
        guard !glanced, !finishing, !CrabCursor.reduceMotion else { return }
        glanced = true
        let steps: [(TimeInterval, CrabCursor.Eyes?)] = [(0, .look(dx: -1, dy: 0)), (0.28, .look(dx: 1, dy: 0)), (0.56, .look(dx: -1, dy: 0)), (0.84, nil)]
        for (delay, eyes) in steps {
            glanceTimers.append(Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.finishing else { return }
                    self.glance = eyes
                    self.updateCursor()
                }
            })
        }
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
        // Start dressed for the occasion (carrying the basket while collecting), not in the plain pose.
        cursor = CrabCursor.cursor(pose)
        window?.invalidateCursorRects(for: self)
        if let window, bounds.contains(window.mouseLocationOutsideOfEventStream) {
            hoverPoint = window.mouseLocationOutsideOfEventStream
            // Before the first-ever entrance, the small crab mustn't show: the normal pointer stays
            // until the big crab springs up a beat later and takes its place.
            if Greeting.firstMeetingPending, !CrabCursor.reduceMotion {
                cursor = NSCursor.arrow
                window.invalidateCursorRects(for: self)
                cursor.set()
            }
        }
        // Started from the menu, the menu closing can put the normal pointer back after the crab was set,
        // and nothing changes it again until the mouse moves. So set the crab again a moment later.
        for delay in [0.08, 0.25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.showCursor()
            }
        }
        // Wait a beat, so the window is on screen before the first frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !self.finishing else { return }
            self.sayHello()
        }
    }

    override func cursorUpdate(with event: NSEvent) { cursor.set() }

    /// Shows the current crab pointer straight away, without waiting for the mouse to move.
    func showCursor() {
        guard !finishing, introStart == nil || introHandedOver, window?.isVisible == true, mouseIsHere else { return }
        window?.invalidateCursorRects(for: self)
        cursor.set()
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        noteActivity()
        noteModifiers(event.modifierFlags)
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
        CrabSounds.grab()
        // The big claw snaps shut as you press, like a pinch; it opens again as you drag or let go.
        if !CrabCursor.reduceMotion {
            actTimer?.invalidate(); act = nil   // a shrug or greeting still playing gives way
            if introStart != nil { endIntro() }
            clawOpen = false
            pressedAt = ProcessInfo.processInfo.systemUptime
            updateCursor()
        }
    }

    private var pressedAt: TimeInterval = 0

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
            // No waiting: the crab carries on in the notice, which appears right away.
            let select = onSelect
            let asOneLine = event.modifierFlags.contains(.shift), inSecret = event.modifierFlags.contains(.option)
            updateCursor()
            select?(rect, asOneLine, inSecret)
        } else {
            startPoint = nil
            currentPoint = nil
            needsDisplay = true
            // Just a click: the claw has snapped shut on nothing. Hold the snap a beat (so even a quick click
            // shows it), then a little shrug — little claw up, eyes up, mouth flat — and back to normal.
            clawOpen = true
            if !CrabCursor.reduceMotion {
                let shut = max(0.12 - (ProcessInfo.processInfo.systemUptime - pressedAt), 0.04)
                let huh = Pose(eyes: .look(dx: 0, dy: -1), mouth: .flat), flick = Pose(eyes: .look(dx: 0, dy: -1), pawUp: true, mouth: .flat)
                // Holding the one-liner pennant, the shrug becomes two quick flag waves from the little claw.
                play(oneLine ? [(Pose(clawOpen: false, eyes: gaze), shut), (flick, 0.12), (huh, 0.09), (flick, 0.12), (huh, 0.12)]
                             : [(Pose(clawOpen: false, eyes: gaze), shut), (flick, 0.42)])
            } else {
                updateCursor()
            }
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
        drawIntro()
        switch Self.style {
        case .screenshot:
            // Like macOS's own ⇧⌘4: the screen isn't dimmed, just a soft grey box.
            guard let rect else { return }
            NSColor(white: 0.55, alpha: 0.32).setFill()
            rect.fill()
            let edge = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            NSColor(white: 1, alpha: 0.75).setStroke()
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
        var pose = basePose
        pose.pennant = oneLine
        pose.ninja = secret
        pose.basket = collecting
        pose.basketFill = min(Basket.shared.count, 2)
        if secret, let glance { pose.eyes = glance }
        return pose
    }

    private var basePose: Pose {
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
        // During the first-ever entrance the big crab is drawn in the window, and the real cursor stays hidden.
        if introStart != nil, !introHandedOver { return }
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
        guard !CrabCursor.reduceMotion, mouseIsHere else { showCrabAgain(); scheduleIdle(); return }
        // The very first time ever: the big entrance.
        if Greeting.takeFirstMeeting() {
            _ = Greeting.takeDailyWave()
            meetCrabby()
            return
        }
        showCrabAgain()
        // The first time today: a wave and a little "hi!" beside the crab.
        if Greeting.takeDailyWave() {
            let up = Pose(eyes: .happy, pawUp: true, extra: .hi), down = Pose(eyes: .happy, extra: .hi)
            play([(up, 0.16), (down, 0.12), (up, 0.16), (down, 0.12), (up, 0.5)]) { [weak self] in self?.scheduleIdle() }
            return
        }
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
        introTimer?.invalidate(); introTimer = nil
        [restTimer, standTimer, blinkTimer, actTimer, idleTimer].forEach { $0?.invalidate() }
        glanceTimers.forEach { $0.invalidate() }
        restTimer = nil; standTimer = nil; blinkTimer = nil; actTimer = nil; idleTimer = nil
        trackingAreas.forEach(removeTrackingArea)
    }

    // MARK: First meeting

    /// The very first capture ever: Crabby springs up big right at the pointer, wide-eyed, waves "hi!",
    /// then shrinks down onto the pointer and becomes the cursor, with a snip and a ripple from its claw.
    private var introStart: TimeInterval?
    private var introHandedOver = false
    private var introTimer: CADisplayLink?
    private var introDirty: NSRect = .zero
    private static var blank: NSCursor { CrabCursor.hidden }
    private static var bigCrabs: [Pose: NSImage] = [:]

    private enum Intro {
        static let pop = 0.42, waveEnd = 1.2, shrinkEnd = 1.75, rippleEnd = 2.25
        static let big: CGFloat = 3
        /// When the normal pointer gives way: the big crab is already half there.
        static let swap = 0.04
    }

    /// If the pointer was hidden for an entrance that isn't happening after all, the small crab comes back.
    private func showCrabAgain() {
        if cursor === Self.blank || cursor === NSCursor.arrow, introStart == nil { updateCursor() }
    }

    private func meetCrabby() {
        introStart = ProcessInfo.processInfo.systemUptime
        introHandedOver = false
        // The normal pointer stays a moment longer: it's hidden on the first frame the big crab can be seen.
        // In step with the screen's refresh, so the motion is as smooth as the display allows.
        let link = displayLink(target: self, selector: #selector(introFrame))
        link.add(to: .main, forMode: .common)
        introTimer = link
        introTick()
    }

    private var introTime: Double { introStart.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0 }

    private var pointer: CGPoint {
        guard let window else { return .zero }
        return convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    @objc private func introFrame(_ link: CADisplayLink) { introTick() }

    private func introTick() {
        guard introStart != nil, !finishing else { return }
        let t = introTime
        setNeedsDisplay(introDirty)
        if t >= Intro.rippleEnd { endIntro(); return }
        if t >= Intro.swap, !introHandedOver, cursor !== Self.blank {
            cursor = Self.blank
            window?.invalidateCursorRects(for: self)
            if mouseIsHere { cursor.set() }
        }
        if t >= Intro.shrinkEnd, !introHandedOver {
            // It lands: now it's the real cursor. A quick snip-snip to say "ready".
            introHandedOver = true
            CrabSounds.snip()
            let shut = Pose(clawOpen: false, eyes: .happy), open = Pose(eyes: .happy)
            play([(shut, 0.07), (open, 0.07), (shut, 0.07), (open, 0.35)]) { [weak self] in self?.scheduleIdle() }
        }
        // Everything the next frame may touch: the big crab (with its "hi!" and shadow) and the ripple.
        let p = pointer, reach = 40 * Intro.big
        introDirty = NSRect(x: p.x - 30 * Intro.big, y: p.y - reach, width: reach + 50 * Intro.big, height: reach + 30 * Intro.big).integral
        setNeedsDisplay(introDirty)
    }

    private func endIntro() {
        introTimer?.invalidate(); introTimer = nil
        setNeedsDisplay(introDirty)
        let wasHandedOver = introHandedOver
        introStart = nil
        introHandedOver = false
        if !wasHandedOver { act = nil; updateCursor() }
    }

    private func drawIntro() {
        guard introStart != nil else { return }
        let t = introTime, p = pointer
        func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }

        guard t < Intro.shrinkEnd else {
            // The ripple from the claw as it lands.
            let k = min((t - Intro.shrinkEnd) / (Intro.rippleEnd - Intro.shrinkEnd), 1)
            let r = 5 + 26 * CGFloat(1 - pow(1 - k, 3))
            let ring = NSBezierPath(ovalIn: NSRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            ring.lineWidth = 2.5 * CGFloat(1 - k) + 0.5
            NSColor(cgColor: CrabArt.coral)!.withAlphaComponent(0.7 * (1 - k)).setStroke()
            ring.stroke()
            return
        }

        var pose: Pose, scale: CGFloat, alpha: CGFloat = 1
        if t < Intro.pop {
            // Springs up out of nowhere, a touch too far, then settles: wide-eyed, "oh! hello".
            let x = t / Intro.pop
            let spring = 1 - exp(-5.5 * x) * cos(x * .pi * 1.6)
            scale = Intro.big * CGFloat(spring) / CGFloat(1 - exp(-5.5) * cos(.pi * 1.6))
            alpha = CGFloat(ease(t / 0.12))
            pose = Pose(eyes: .wide, mouth: .open)
        } else if t < Intro.waveEnd {
            let wave = Int((t - Intro.pop) / 0.17) % 2 == 0
            scale = Intro.big
            pose = Pose(eyes: .happy, pawUp: wave, extra: .hi)
        } else {
            // Down onto the pointer, eyes on where you'll aim.
            let x = min(max((t - Intro.waveEnd) / (Intro.shrinkEnd - Intro.waveEnd), 0), 1)
            let k = x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
            scale = Intro.big - (Intro.big - 1) * CGFloat(k)
            pose = Pose(eyes: k < 0.4 ? .happy : CrabCursor.restingEyes)
        }
        // The shadow fades out as it shrinks, so the hand-over to the real cursor (which has none) is seamless.
        let lift = (scale - 1) / (Intro.big - 1)
        guard scale > 0.05 else { return }

        let image = Self.bigCrab(pose)
        // Keep the claw's mouth (the hotspot) right on the pointer at every size.
        let aim = CGPoint(x: CrabArt.aim.x / 2 + CrabArt.paddingPoints, y: CrabArt.aim.y / 2 + CrabArt.paddingPoints)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let frame = NSRect(x: p.x - aim.x * scale, y: p.y + aim.y * scale - size.height, width: size.width, height: size.height)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22 * alpha * max(lift, 0))
        shadow.shadowBlurRadius = 2 + 2 * scale
        shadow.shadowOffset = NSSize(width: 0, height: -1 - scale)
        shadow.set()
        image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: alpha)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The crab drawn sharp enough to show three times cursor size on a Retina screen.
    private static func bigCrab(_ pose: Pose) -> NSImage {
        if let cached = bigCrabs[pose] { return cached }
        let image = NSImage(size: NSSize(width: CrabArt.widthPoints(pose), height: CrabArt.sizePoints))
        image.addRepresentation(CrabArt.bitmap(pose, scale: 8))
        bigCrabs[pose] = image
        return image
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
