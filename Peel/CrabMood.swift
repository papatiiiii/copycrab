import AppKit
import SwiftUI

// The crab's personality outside the cursor: what the notices say, what it wears,
// the weekly word count, the menu bar crab's moods and the little "got it" pop-up.

// MARK: - Notices

/// Short, warm lines for the notice. Picked at random so it doesn't feel canned.
@MainActor
enum Quips {
    static func copied(_ result: StructuredText) -> String {
        if case .list(let list)? = result.blocks.first(where: { if case .list = $0 { true } else { false } }),
           list.items.count > 1, Bool.random() {
            return "Pinched a list of \(list.items.count)"
        }
        let words = CrabStats.wordCount(result)
        if words > 1, Bool.random() {
            return ["Nabbed \(words) words", "Snipped \(words) words"].randomElement()!
        }
        return ["Snipped!", "Pinched it!", "Got it!", "Nabbed!"].randomElement()!
    }

    static let noText = "Nothing to pinch here"
    static let noPermission = "I can’t see! Turn on Screen Recording for SnipSnip"
    static let failed = "Couldn’t read the screen. Try again?"
}

// MARK: - Weekly stats

/// How many words SnipSnip has pinched this week. Just a number, kept on this Mac.
@MainActor
final class CrabStats: ObservableObject {
    static let shared = CrabStats()
    @Published private(set) var wordsThisWeek = 0

    private let wordsKey = "statsWords", weekKey = "statsWeek"

    private init() { refresh() }

    nonisolated static func wordCount(_ result: StructuredText) -> Int {
        result.plainText(keepLineBreaks: false).split(whereSeparator: \.isWhitespace).count
    }

    private static var thisWeek: String {
        let parts = Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: .now)
        return "\(parts.yearForWeekOfYear ?? 0)-\(parts.weekOfYear ?? 0)"
    }

    /// Starts again from zero when a new week begins.
    func refresh() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: weekKey) != Self.thisWeek {
            defaults.set(Self.thisWeek, forKey: weekKey)
            defaults.set(0, forKey: wordsKey)
        }
        wordsThisWeek = defaults.integer(forKey: wordsKey)
    }

    func add(_ result: StructuredText) {
        refresh()
        wordsThisWeek += Self.wordCount(result)
        UserDefaults.standard.set(wordsThisWeek, forKey: wordsKey)
    }

    var line: String? {
        guard wordsThisWeek > 0 else { return nil }
        let number = wordsThisWeek.formatted()
        return "Pinched \(number) \(wordsThisWeek == 1 ? "word" : "words") this week 🦀"
    }
}

// MARK: - Outfits

/// What the crab wears today. Night beats December beats summer Fridays.
enum Outfit: Hashable {
    case none, santaHat, nightcap, sunglasses

    static var current: Outfit {
        if let forced = UserDefaults.standard.string(forKey: "outfit") {   // for trying them: defaults write … outfit santa
            switch forced {
            case "santa": return .santaHat
            case "nightcap": return .nightcap
            case "shades": return .sunglasses
            case "none": return .none
            default: break
            }
        }
        let parts = Calendar.current.dateComponents([.hour, .month, .weekday], from: .now)
        if let hour = parts.hour, hour < 5 { return .nightcap }
        if parts.month == 12 { return .santaHat }
        if let month = parts.month, (6...8).contains(month), parts.weekday == 6 { return .sunglasses }
        return .none
    }

    static var isLateNight: Bool { (Calendar.current.dateComponents([.hour], from: .now).hour ?? 12) < 5 }
}

// MARK: - The menu bar crab

/// The menu bar crab's mood: it snaps its claws while reading, cheers when text is copied,
/// looks sad when there was nothing to read and gets sleepy late at night.
@MainActor
final class MenuBarCrab: ObservableObject {
    static let shared = MenuBarCrab()

    enum Mood: Hashable { case normal, snap, happy, sad, sleepy }

    @Published private(set) var image: NSImage
    private var mood: Mood = .normal
    private var snapTimer: Timer?
    private var settleTask: Task<Void, Never>?
    private var clock: Timer?

    private init() {
        image = MenuBarCrabArt.image(.normal, outfit: Outfit.current)
        // Every minute: late-night sleepiness and outfits change with the clock.
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { MenuBarCrab.shared.refresh() }
        }
        refresh()
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func show(_ mood: Mood) {
        self.mood = mood
        image = MenuBarCrabArt.image(mood, outfit: Outfit.current)
    }

    /// Back to resting (or sleepy, late at night), unless it's busy.
    func refresh() {
        guard snapTimer == nil, settleTask == nil else { return }
        show(Outfit.isLateNight ? .sleepy : .normal)
    }

    func startReading() {
        settleTask?.cancel(); settleTask = nil
        guard !reduceMotion else { return }
        var shut = false
        snapTimer?.invalidate()
        snapTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { _ in
            MainActor.assumeIsolated {
                shut.toggle()
                MenuBarCrab.shared.show(shut ? .snap : .normal)
            }
        }
        show(.snap)
    }

    /// Stops snapping and shows how it went for a moment.
    func finishReading(_ outcome: Mood?) {
        snapTimer?.invalidate(); snapTimer = nil
        guard let outcome, !reduceMotion else { refresh(); return }
        show(outcome)
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self.settleTask = nil
            self.refresh()
        }
    }
}

/// The menu bar crab, drawn as a template image (macOS tints it for light and dark menu bars).
/// Drawn on a 36-unit grid, y pointing down. tools/make-menu-bar-icon.swift previews it.
enum MenuBarCrabArt {
    static let heightPoints: CGFloat = 16
    /// The artwork's bounds on the grid.
    static let bounds = CGRect(x: 0.6, y: 7, width: 34.8, height: 25.2)
    static var widthPoints: CGFloat { (heightPoints * bounds.width / bounds.height).rounded() }

    private static var cache: [String: NSImage] = [:]

    static func image(_ mood: MenuBarCrab.Mood, outfit: Outfit) -> NSImage {
        let key = "\(mood)-\(outfit)"
        if let cached = cache[key] { return cached }
        let image = NSImage(size: NSSize(width: widthPoints, height: heightPoints), flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let unit = rect.height / bounds.height
            c.scaleBy(x: unit, y: unit)
            c.translateBy(x: -bounds.minX + (rect.width / unit - bounds.width) / 2, y: -bounds.minY)
            draw(mood, outfit: outfit, in: c)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "SnipSnip"
        cache[key] = image
        return image
    }

    private static func claw(_ c: CGContext, _ ctr: CGPoint, _ r: CGFloat, facing: CGFloat, open: CGFloat) {
        let p = CGMutablePath()
        p.move(to: ctr); p.addArc(center: ctr, radius: r, startAngle: facing + open / 2, endAngle: facing - open / 2 + 2 * .pi, clockwise: false); p.closeSubpath()
        c.addPath(p); c.fillPath()
    }

    /// Draws into a context whose y points down (as in the images above and in the tool's preview).
    static func draw(_ mood: MenuBarCrab.Mood, outfit: Outfit, in c: CGContext) {
        c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))
        c.setLineCap(.round); c.setLineJoin(.round)
        let cheer = mood == .happy
        for m in [CGFloat(1), -1] {
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 18 + (x - 18) * m, y: y) }
            // Arms bend outward like ( ), claws just above the body's top corners. Cheering: claws a little higher.
            c.setLineWidth(2.3)
            let lift: CGFloat = cheer ? 2.2 : 0
            c.move(to: pt(10, 19)); c.addQuadCurve(to: pt(4.8, 13.5 - lift), control: pt(3.4, 19.6 - lift / 2)); c.strokePath()
            let facing: CGFloat = m == 1 ? -.pi / 2 + 0.55 : -.pi / 2 - 0.55
            let open: CGFloat = mood == .snap || mood == .sad ? 0.12 : cheer ? 1.1 : 0.85
            claw(c, pt(5.2, 11.4 - lift), 4.1, facing: facing, open: open)
            c.setLineWidth(2.1)
            c.move(to: pt(10.5, 23)); c.addQuadCurve(to: pt(5, 28.5), control: pt(5.5, 23.5)); c.strokePath()
            c.move(to: pt(12.5, 25.5)); c.addQuadCurve(to: pt(9.5, 31), control: pt(9.5, 26.5)); c.strokePath()
        }
        c.fillEllipse(in: CGRect(x: 8, y: 14, width: 20, height: 13.5))

        // The face is cut out of the body.
        c.setBlendMode(.clear)
        let eyes = [CGPoint(x: 14.5, y: 19.7), CGPoint(x: 21.5, y: 19.7)]
        switch mood {
        case .happy:
            c.setLineWidth(1.5)
            for e in eyes {
                c.move(to: CGPoint(x: e.x - 1.6, y: e.y + 0.9)); c.addLine(to: CGPoint(x: e.x, y: e.y - 0.9))
                c.addLine(to: CGPoint(x: e.x + 1.6, y: e.y + 0.9)); c.strokePath()
            }
        case .sleepy:
            c.setLineWidth(1.4)
            for e in eyes { c.move(to: CGPoint(x: e.x - 1.5, y: e.y + 0.4)); c.addLine(to: CGPoint(x: e.x + 1.5, y: e.y + 0.4)); c.strokePath() }
        default:
            if outfit == .sunglasses {
                // Shades: one wide visor across both eyes.
                c.fill(CGRect(x: 12.2, y: 18.2, width: 11.6, height: 2.8))
            } else {
                for e in eyes { c.fillEllipse(in: CGRect(x: e.x - 1.4, y: e.y - 1.5, width: 2.8, height: 3)) }
            }
        }
        c.setLineWidth(1.6)
        if mood == .sad {
            c.addArc(center: CGPoint(x: 18, y: 25.6), radius: 2, startAngle: .pi + 0.6, endAngle: 2 * .pi - 0.6, clockwise: false)
        } else {
            c.addArc(center: CGPoint(x: 18, y: 21.4), radius: 2, startAngle: 0.5, endAngle: .pi - 0.5, clockwise: false)
        }
        c.strokePath()
        c.setBlendMode(.normal)

        // A little hat: a cone drooping right, with a gap above the body and a bobble.
        if outfit == .santaHat || outfit == .nightcap {
            let hat = CGMutablePath()
            hat.move(to: CGPoint(x: 13, y: 13.2))
            hat.addQuadCurve(to: CGPoint(x: 23.6, y: 8.4), control: CGPoint(x: 15.5, y: 6.6))
            hat.addQuadCurve(to: CGPoint(x: 23, y: 13.2), control: CGPoint(x: 20.5, y: 9.8))
            hat.closeSubpath()
            c.setBlendMode(.clear); c.setLineWidth(1.6); c.addPath(hat); c.strokePath(); c.setBlendMode(.normal)
            c.addPath(hat); c.fillPath()
            c.fillEllipse(in: CGRect(x: 22.4, y: 7.2, width: 2.6, height: 2.6))
        }
    }
}

// MARK: - "Got it" pop-up

/// After a capture, a little crab pops up next to the pointer holding the scrap it caught
/// (or dances, if the text mentions crabs). Its own click-through window, so the real cursor
/// and your app come back straight away.
@MainActor
enum CaughtItPopup {
    private static var panel: NSPanel?

    static func show(at point: NSPoint, dance: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        panel?.orderOut(nil)
        let side = CrabArt.sizePoints * 1.25
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.imageScaling = .scaleProportionallyUpOrDown
        let newPanel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.level = .screenSaver
        newPanel.ignoresMouseEvents = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        newPanel.contentView = view
        // Just below and to the right of the pointer, so it never sits under it.
        let origin = NSPoint(x: point.x + 10, y: point.y - side - 6)
        newPanel.setFrameOrigin(origin)
        panel = newPanel

        let outfit = Outfit.current
        typealias P = CrabCursor.Pose
        var frames: [(P, TimeInterval, CGFloat)] = []   // pose, how long, lift in points
        if dance {
            for i in 0..<6 {
                frames.append((P(clawOpen: i % 2 == 0, eyes: .happy, step: i % 2 + 1, pawUp: true, lean: i % 2 == 0 ? -1 : 1), 0.15, i % 2 == 0 ? 2 : 0))
            }
        } else {
            let caught = P(clawOpen: false, eyes: .happy, extra: .scrap)
            frames = [(caught, 0.1, 0), (caught, 0.14, 3), (caught, 0.18, 0)]
        }
        for i in frames.indices { frames[i].0.outfit = outfit }

        func play(_ index: Int) {
            guard panel === newPanel else { return }
            guard index < frames.count else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    newPanel.animator().alphaValue = 0
                    newPanel.animator().setFrameOrigin(NSPoint(x: origin.x, y: origin.y + 6))
                } completionHandler: {
                    MainActor.assumeIsolated {
                        newPanel.orderOut(nil)
                        if panel === newPanel { panel = nil }
                    }
                }
                return
            }
            let (pose, duration, lift) = frames[index]
            view.image = CrabCursor.image(pose)
            newPanel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y + lift))
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { play(index + 1) }
        }
        newPanel.orderFrontRegardless()
        play(0)
    }
}
