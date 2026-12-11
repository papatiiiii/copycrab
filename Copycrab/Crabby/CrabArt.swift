// Crabby artwork: © 2026 Thomas Bossee, all rights reserved. Not covered by the MIT licence (see LICENSE).
import AppKit

/// Copycrab's capture cursor: a little crab whose big claw snips. You aim with the claw's mouth.
/// Drawn in code (not from image files) so every pose — claw, gaze, blink — stays sharp at any scale.
@MainActor
enum CrabCursor {
    enum Eyes: Hashable {
        /// Pupils shifted towards a direction: dx, dy in -1...1 (y pointing down).
        case look(dx: Int, dy: Int)
        case blink
        /// Happy squint ^ ^, just after a snip.
        case happy
        /// Small pupils in big whites: startled, or "whoa".
        case wide
        /// Lids half down, still looking along dx, dy: concentrating on a small box.
        case focused(dx: Int, dy: Int)
        /// Heavy lids, nearly asleep.
        case sleepy
        /// Lids slanting down at the outer corners, looking down.
        case sad
        /// One eye looking at the claw, the other a happy ^.
        case wink
    }

    enum Mouth: Hashable { case smile, frown, open, flat }
    enum Extra: Hashable {
        case none
        /// Floating z's while dozing, frames 0...2.
        case zzz(Int)
        /// A bubble drifting up, frames 0...2.
        case bubble(Int)
        /// A snipped scrap of paper held up in the big claw: got it!
        case scrap
        /// "hi!" floating beside the crab: the once-a-day hello.
        case hi
    }

    /// Everything a single cursor frame can show.
    struct Pose: Hashable {
        var clawOpen = true
        var eyes: Eyes = .look(dx: -1, dy: -1)
        /// 0 standing, 1 and 2 the two halves of a scuttle.
        var step = 0
        /// The little claw raised, as in a wave.
        var pawUp = false
        var mouth: Mouth = .smile
        var extra: Extra = .none
        /// Leaning sideways: -1 left, 0 upright, 1 right. Turns around the hotspot, so aiming never shifts.
        var lean = 0
        /// Sat down (dozing): body lower, legs folded, little claw resting by its side. The big claw stays put.
        var sitting = false
        /// A proud little hop, 1 pt up.
        var hop = false
        /// ⌥ held: a black ninja mask with fluttering tails. Pinching in secret, nothing kept.
        var ninja = false
        /// ⇧ held: a yellow "1" pennant held up in the little claw. One line.
        var pennant = false
        /// Collecting: a little wicker basket of snips hangs from the little claw. With ⇧ too, the "1" pennant is planted in it.
        var basket = false
        /// How full the basket looks: 0 empty (just switched on), 1 one snip, 2 two or more.
        var basketFill = 0
        /// Whether the basket shows (always while collecting: carried, or set down beside a dozing crab).
        var showsBasket: Bool { basket }
    }

    static let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// Looking up-left at where you aim.
    static let restingEyes = Eyes.look(dx: -1, dy: -1)

    /// A pose as a sharp image at every screen scale.
    static func image(_ pose: Pose) -> NSImage {
        let image = NSImage(size: NSSize(width: CrabArt.widthPoints(pose), height: CrabArt.sizePoints))
        for scale in [1, 2, 3] { image.addRepresentation(CrabArt.bitmap(pose, scale: scale)) }
        return image
    }

    /// The crab with its sticker outline, drawn from scratch at whatever size and screen scale it's shown at.
    static func badge(_ pose: Pose, height: CGFloat) -> NSImage {
        // The crab's own bounds on the grid (claws to toes).
        // (Wider with the one-liner pennant, which flies out to the right, or the basket, which hangs there.)
        let art = pose.showsBasket ? CGRect(x: 1, y: 2, width: pose.pennant ? 97 : 82, height: 61)
            : pose.pennant ? CGRect(x: 1, y: -2, width: 84, height: 65) : CGRect(x: 1, y: 2, width: 65, height: 61)   // includes the sticker outline
        let size = NSSize(width: (height * art.width / art.height).rounded(), height: height)
        return NSImage(size: size, flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let unit = rect.height / art.height
            c.scaleBy(x: unit, y: unit)
            c.translateBy(x: -art.minX, y: -art.minY)
            CrabArt.draw(pose, haloExtra: 5, in: c)
            return true
        }
    }

    /// Where the big claw's mouth sits, in points from the image's top-left.
    private static let hotSpot = NSPoint(x: 4.5 + CrabArt.paddingPoints, y: 5.5 + CrabArt.paddingPoints)

    private static var cache: [Pose: NSCursor] = [:]

    /// An invisible pointer, for when Crabby is drawn big in the window instead.
    static let hidden = NSCursor(image: NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }, hotSpot: .zero)

    static func cursor(clawOpen: Bool, eyes: Eyes, step: Int = 0) -> NSCursor {
        cursor(Pose(clawOpen: clawOpen, eyes: eyes, step: step))
    }

    static func cursor(_ pose: Pose) -> NSCursor {
        if let cached = cache[pose] { return cached }
        let cursor = NSCursor(image: image(pose), hotSpot: hotSpot)
        cache[pose] = cursor
        return cursor
    }
}

/// The drawing itself, on a 64-unit grid with y pointing down. Also used by tools/make-crab-cursor.swift.
enum CrabArt {
    static let grid: CGFloat = 64            // the crab is drawn on a 64-unit grid = 32 pt
    /// Clear space around the crab so its white outline never touches the image edge.
    static let paddingPoints: CGFloat = 2
    static let sizePoints: CGFloat = 32 + 2 * paddingPoints
    /// Wider for the "hi!" frames, which say it to the right of the crab (the hotspot doesn't move).
    static func widthPoints(_ pose: CrabCursor.Pose) -> CGFloat { pose.extra == .hi || pose.pennant || pose.showsBasket ? sizePoints + 15 : sizePoints }
    static let coral = CGColor(srgbRed: 1.0, green: 0.36, blue: 0.27, alpha: 1)
    static let black = CGColor(gray: 0.05, alpha: 1)
    static let white = CGColor(gray: 1, alpha: 1)
    static let line: CGFloat = 3.0          // black outline
    static let legWidth: CGFloat = 4.2
    static let eyeCentres = [CGPoint(x: 33, y: 28.5), CGPoint(x: 44, y: 28.5)]
    /// How far the body sinks when the crab sits down, in grid units (1.5 pt).
    static let sitDrop: CGFloat = 3

    static func bitmap(clawOpen: Bool, eyes: CrabCursor.Eyes, step: Int = 0, scale: Int) -> NSBitmapImageRep {
        bitmap(CrabCursor.Pose(clawOpen: clawOpen, eyes: eyes, step: step), scale: scale)
    }

    /// The hotspot (the big claw's mouth) on the grid; leaning turns around it.
    static let aim = CGPoint(x: 9, y: 11)

    static func bitmap(_ pose: CrabCursor.Pose, scale: Int) -> NSBitmapImageRep {
        let pixels = Int(sizePoints) * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(widthPoints(pose)) * scale, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        let unit = CGFloat(scale) * 32 / grid     // pixels per grid unit
        c.translateBy(x: 0, y: CGFloat(pixels))
        c.scaleBy(x: unit, y: -unit)
        c.translateBy(x: paddingPoints * grid / 32, y: paddingPoints * grid / 32)
        if pose.hop { c.translateBy(x: 0, y: -2) }
        if pose.lean != 0 {
            c.translateBy(x: aim.x, y: aim.y); c.rotate(by: CGFloat(pose.lean) * 0.07); c.translateBy(x: -aim.x, y: -aim.y)
        }
        draw(pose, in: c)
        rep.size = NSSize(width: sizePoints, height: sizePoints)   // set after drawing, so the context isn't pre-scaled
        return rep
    }

    /// A claw: a round mitten with a V-shaped mouth facing `facing` (radians), open by `open` radians.
    private static func claw(center c: CGPoint, radius r: CGFloat, facing: CGFloat, open: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: facing + open / 2, endAngle: facing - open / 2 + 2 * .pi, clockwise: false)
        p.closeSubpath()
        return p
    }

    private static func parts(clawOpen open: Bool, step: Int, pawUp: Bool, sitting: Bool, carrying: Bool = false) -> [(CGPath, fill: CGColor?)] {
        var parts: [(CGPath, fill: CGColor?)] = []
        // Four little legs, two a side, each a bent "elbow" curving out and down. Mirrored left/right.
        // While walking, one side steps (upper leg reaches out, lower leg tucks in) and then the other.
        let legs = CGMutablePath()
        for mirror in [CGFloat(1), -1] {
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 39 + (x - 39) * mirror, y: y) }
            let stepping = (step == 1 && mirror == 1) || (step == 2 && mirror == -1)
            if sitting {
                legs.move(to: pt(28, 49)); legs.addQuadCurve(to: pt(19, 54), control: pt(21.5, 49))
                legs.move(to: pt(32, 53)); legs.addQuadCurve(to: pt(25.5, 57), control: pt(27, 54))
            } else if stepping {
                legs.move(to: pt(28, 46)); legs.addQuadCurve(to: pt(17.5, 49.5), control: pt(22, 42.5))
                legs.move(to: pt(31.5, 50)); legs.addQuadCurve(to: pt(31.5, 59.5), control: pt(29, 54))
            } else {
                legs.move(to: pt(28, 46)); legs.addQuadCurve(to: pt(19.5, 54), control: pt(20, 46.5))
                legs.move(to: pt(31.5, 50)); legs.addQuadCurve(to: pt(26.5, 58.5), control: pt(26.5, 51))
            }
        }
        parts.append((legs, nil))
        let arms = CGMutablePath()
        arms.move(to: CGPoint(x: 28, y: 40)); arms.addLine(to: CGPoint(x: 20, y: 27))
        if sitting {
            arms.move(to: CGPoint(x: 50, y: 44)); arms.addLine(to: CGPoint(x: 53, y: 47))
        } else if carrying {
            // Carrying the basket: the little arm reaches out to the side, claw up, gripping the handle.
            arms.move(to: CGPoint(x: 51, y: 38)); arms.addQuadCurve(to: basketClaw, control: CGPoint(x: 58, y: 29))
        } else if pawUp {
            arms.move(to: CGPoint(x: 50, y: 39)); arms.addQuadCurve(to: CGPoint(x: 55, y: 26), control: CGPoint(x: 57, y: 35))
        } else {
            arms.move(to: CGPoint(x: 50, y: 39)); arms.addLine(to: CGPoint(x: 52.5, y: 34))
        }
        parts.append((arms, nil))
        let drop: CGFloat = sitting ? sitDrop : 0
        parts.append((CGPath(ellipseIn: CGRect(x: 23, y: 33 + drop, width: 32, height: 20), transform: nil), coral))
        let paw = sitting ? CGPoint(x: 55, y: 49) : carrying ? basketClaw : pawUp ? CGPoint(x: 55.5, y: 21.5) : CGPoint(x: 53.5, y: 31)
        let pawFacing: CGFloat = sitting ? -.pi / 5 : carrying ? .pi / 2 : pawUp ? -.pi / 2 : -.pi / 2.6
        parts.append((claw(center: paw, radius: 6, facing: pawFacing, open: open && !sitting ? 0.9 : 0.25), coral))
        // Big claw, mouth facing up-left: that's where you aim.
        parts.append((claw(center: CGPoint(x: 17, y: 19), radius: 11.5, facing: -.pi * 0.75, open: open ? 0.75 : 0.12), coral))
        for e in eyeCentres {
            let white: CGColor? = CrabArt.white
            parts.append((CGPath(ellipseIn: CGRect(x: e.x - 5, y: e.y - 5.5 + drop, width: 10, height: 11), transform: nil), white))
        }
        return parts
    }

    static func draw(clawOpen: Bool, eyes: CrabCursor.Eyes, step: Int = 0, in c: CGContext) {
        draw(CrabCursor.Pose(clawOpen: clawOpen, eyes: eyes, step: step), in: c)
    }

    /// `haloExtra`: how much wider the white sticker outline is than the black one. The cursor's is thick so it
    /// shows on any background; the notice's is a thin edge so the black outline still reads on dark material.
    static func draw(_ pose: CrabCursor.Pose, haloExtra: CGFloat = 5, in c: CGContext) {
        let eyes = pose.eyes
        c.setLineCap(.round); c.setLineJoin(.round)
        // Holding the pennant, the little claw never lets go: "paw up" becomes a flick of the wrist that waves the flag.
        let flagWave = pose.pennant && pose.pawUp && !pose.sitting && !pose.showsBasket
        var parts = parts(clawOpen: pose.clawOpen, step: pose.step,
                          pawUp: pose.pawUp && !pose.pennant && !pose.showsBasket, sitting: pose.sitting, carrying: pose.showsBasket && !pose.sitting)
        var flick = wristFlick
        if flagWave, let paw = parts[3].0.copy(using: &flick) { parts[3].0 = paw }
        if pose.ninja {
            // Ninja: a black suit and a black mask around the eyes, red headband tails flying. The claws stay coral.
            drawNinjaTails(drop: pose.sitting ? sitDrop : 0, in: c)
            parts[2].fill = ninjaSuit
            let drop: CGFloat = pose.sitting ? sitDrop : 0
            parts.insert((CGPath(roundedRect: CGRect(x: 24.5, y: 22 + drop, width: 28, height: 13), cornerWidth: 6.5, cornerHeight: 6.5, transform: nil), ninjaSuit), at: 3)
            // The red headband along the top of the mask; its knot and tails fly out on the right.
            parts.insert((CGPath(roundedRect: CGRect(x: 25.5, y: 18.5 + drop, width: 26, height: 5.5), cornerWidth: 2.75, cornerHeight: 2.75, transform: nil), ninjaRed), at: 4)
        }
        // The pennant goes behind the crab, so the little claw's pincers overlap the stick: held, not stuck on.
        if pose.pennant, !pose.showsBasket, !pose.sitting { drawPennant(in: c, front: false, waving: flagWave) }
        // White sticker outline around everything.
        for (index, (path, fill)) in parts.enumerated() {
            c.addPath(path); c.setStrokeColor(white); c.setLineWidth((index == 0 ? legWidth : line) + haloExtra); c.strokePath()
            if fill != nil { c.addPath(path); c.setFillColor(white); c.fillPath() }
        }
        // The basket goes over the crab's white outline but under its fills, so it hangs behind the crab:
        // the little claw closes over the handle and the arm passes in front.
        if pose.showsBasket { drawBasket(in: c, flag: pose.pennant, setDown: pose.sitting, fill: pose.basketFill) }
        // Fills, then black outlines, part by part (later parts sit on top).
        for (index, (path, fill)) in parts.enumerated() {
            if let fill { c.addPath(path); c.setFillColor(fill); c.fillPath() }
            // The legs (first part) are chunkier than the outlines.
            c.addPath(path); c.setStrokeColor(black); c.setLineWidth(index == 0 ? legWidth : line); c.strokePath()
        }

        let drop: CGFloat = pose.sitting ? sitDrop : 0

        // Eyes.
        for (i, e) in eyeCentres.enumerated() { drawEye(eyes, at: CGPoint(x: e.x, y: e.y + drop), left: i == 0, in: c) }

        // Mouth (hidden under a ninja's hood).
        if !pose.ninja { drawMouth(pose.mouth, drop: drop, in: c) }

        drawExtra(pose.extra, in: c)
        if pose.pennant, !pose.showsBasket, !pose.sitting { drawPennant(in: c, front: true, waving: flagWave) }
        // Dozing with ⇧ held: the little claw rests on the ground, so the pennant is stuck in the sand beside it.
        if pose.pennant, !pose.showsBasket, pose.sitting { drawPlantedPennant(in: c) }
    }

    private static func drawMouth(_ mouth: CrabCursor.Mouth, drop: CGFloat, in c: CGContext) {
        c.setStrokeColor(black); c.setFillColor(black); c.setLineWidth(2.4)
        c.saveGState(); c.translateBy(x: 0, y: drop)
        switch mouth {
        case .smile:
            c.addArc(center: CGPoint(x: 39, y: 41), radius: 4, startAngle: 0.35, endAngle: .pi - 0.35, clockwise: false)
            c.strokePath()
        case .frown:
            c.addArc(center: CGPoint(x: 39, y: 48), radius: 4, startAngle: .pi + 0.5, endAngle: 2 * .pi - 0.5, clockwise: false)
            c.strokePath()
        case .open:
            c.fillEllipse(in: CGRect(x: 36.6, y: 41.5, width: 4.8, height: 5.4))
        case .flat:
            c.move(to: CGPoint(x: 36, y: 44)); c.addLine(to: CGPoint(x: 42, y: 44)); c.strokePath()
        }
        c.restoreGState()
    }

    static let ninjaSuit = CGColor(gray: 0.16, alpha: 1)
    static let ninjaRed = CGColor(srgbRed: 0.88, green: 0.1, blue: 0.16, alpha: 1)

    /// The headband's knot: two red tails flying out behind the head, drawn first so the mask covers their root.
    private static func drawNinjaTails(drop: CGFloat, in c: CGContext) {
        let tails = CGMutablePath()
        // From the knot at the band's right end, one tail up and one out, both curving like ribbons in the wind.
        tails.move(to: CGPoint(x: 50.5, y: 21 + drop)); tails.addCurve(to: CGPoint(x: 60, y: 12.5 + drop), control1: CGPoint(x: 55.5, y: 20.5 + drop), control2: CGPoint(x: 56, y: 13.5 + drop))
        tails.move(to: CGPoint(x: 50.5, y: 21.5 + drop)); tails.addCurve(to: CGPoint(x: 61, y: 19.5 + drop), control1: CGPoint(x: 55.5, y: 23 + drop), control2: CGPoint(x: 57.5, y: 18.5 + drop))
        // Sticker style: white halo, black edge, red ribbon.
        c.addPath(tails); c.setStrokeColor(white); c.setLineWidth(2.8 + 2 * line + 4); c.strokePath()
        c.addPath(tails); c.setStrokeColor(black); c.setLineWidth(2.8 + 2 * line); c.strokePath()
        c.addPath(tails); c.setStrokeColor(ninjaRed); c.setLineWidth(2.8); c.strokePath()
    }

    static let pennantYellow = CGColor(srgbRed: 1.0, green: 0.8, blue: 0.12, alpha: 1)

    /// A little yellow "1" pennant held up in the little claw: one line.
    /// Drawn twice: behind the crab (`front` false), so the little claw's pincers overlap the stick's foot,
    /// then the stick's upper part and the flag again in front, so the crab's white outline doesn't cut the stick.
    /// The little claw's wrist (the end of its arm), and the flick that waves the flag: claw and pennant turn together.
    static let wrist = CGPoint(x: 52.5, y: 34)
    static let wristFlick = CGAffineTransform(translationX: wrist.x, y: wrist.y).rotated(by: 0.2).translatedBy(x: -wrist.x, y: -wrist.y)

    private static func drawPennant(in c: CGContext, front: Bool, waving: Bool) {
        c.saveGState(); defer { c.restoreGState() }
        if waving { c.concatenate(wristFlick) }
        // The stick, from inside the little claw up.
        let stick = CGMutablePath()
        if front { stick.move(to: CGPoint(x: 54.75, y: 22)) } else { stick.move(to: CGPoint(x: 54, y: 33)) }
        stick.addLine(to: CGPoint(x: 56, y: 1.5))
        // The pennant flies outward, away from the crab, with a calm, gentle wave.
        let flag = CGMutablePath()
        flag.move(to: CGPoint(x: 56, y: 1.5))
        flag.addQuadCurve(to: CGPoint(x: 81, y: 9.2), control: CGPoint(x: 69, y: 3.8))
        flag.addQuadCurve(to: CGPoint(x: 55.5, y: 17), control: CGPoint(x: 69, y: 14.8))
        flag.closeSubpath()
        // White halos first (stick behind the crab, flag in front), then the black stick on top of them,
        // so no white line ever cuts between the flag and its stick.
        if !front { c.addPath(stick); c.setStrokeColor(white); c.setLineWidth(2.4 + 4); c.strokePath() }
        if front { c.addPath(flag); c.setStrokeColor(white); c.setLineWidth(2.2 + 4); c.strokePath() }
        c.addPath(stick); c.setStrokeColor(black); c.setLineWidth(2.4); c.strokePath()
        guard front else { return }
        c.addPath(flag); c.setFillColor(pennantYellow); c.fillPath()
        c.addPath(flag); c.setStrokeColor(black); c.setLineWidth(2.2); c.strokePath()
        // A bold "1" in the widest part of the flag, near the pole.
        c.setStrokeColor(black); c.setLineWidth(2.8); c.setLineCap(.round); c.setLineJoin(.round)
        c.move(to: CGPoint(x: 61.3, y: 6.2)); c.addLine(to: CGPoint(x: 64, y: 4.3)); c.addLine(to: CGPoint(x: 64, y: 14)); c.strokePath()
    }

    static let wicker = CGColor(srgbRed: 0.91, green: 0.68, blue: 0.38, alpha: 1)
    static let wickerLight = CGColor(srgbRed: 0.97, green: 0.8, blue: 0.53, alpha: 1)
    static let wickerDark = CGColor(srgbRed: 0.66, green: 0.42, blue: 0.18, alpha: 1)
    /// Where the basket hangs (its handle's top), and how far it swings. Tunable for the preview sheet.
    nonisolated(unsafe) static var basketHook = CGPoint(x: 65.5, y: 33)
    nonisolated(unsafe) static var basketTilt: CGFloat = 0
    nonisolated(unsafe) static var basketScale: CGFloat = 0.86
    /// The little claw while carrying: held out to the side, pincers down round the top of the handle.
    static var basketClaw: CGPoint { CGPoint(x: basketHook.x, y: basketHook.y - 3.5) }

    /// Collect mode: a little wicker basket hanging from the little claw by its handle, snips of paper inside.
    /// `flag`: the one-liner's "1" pennant planted in the basket, since the claw is busy holding it.
    private static func drawBasket(in c: CGContext, flag: Bool, setDown: Bool = false, fill: Int = 1) {
        c.saveGState(); defer { c.restoreGState() }
        // Drawn around the handle's top (0, 0), hanging straight down, then moved onto the claw and swung a little.
        // Set down beside a dozing crab, it stands on the ground instead of hanging from the claw.
        let hook = setDown ? CGPoint(x: basketHook.x + 0.5, y: 59 - 25.5 * basketScale) : basketHook
        c.translateBy(x: hook.x, y: hook.y)
        c.rotate(by: basketTilt)
        c.scaleBy(x: basketScale, y: basketScale)
        let handle = CGMutablePath()
        handle.move(to: CGPoint(x: -9, y: 12.5))
        handle.addCurve(to: CGPoint(x: 9, y: 12.5), control1: CGPoint(x: -10.5, y: -1.5), control2: CGPoint(x: 10.5, y: -1.5))
        // A snip of paper with two scribbled lines, standing in the basket.
        func snip(at x: CGFloat, _ y: CGFloat, _ angle: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: -3.6, y: -5, width: 7.2, height: 10), cornerWidth: 1, cornerHeight: 1,
                   transform: [CGAffineTransform(translationX: x, y: y).rotated(by: angle)])
        }
        let snips = fill <= 0 ? [] : fill == 1 ? [snip(at: 0.5, 12, 0.12)] : [snip(at: -2.6, 12.4, -0.22), snip(at: 3, 12.2, 0.22)]
        // The basket: a round-bottomed tub, wider at the top, with a thicker rim.
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -9.5, y: 14))
        body.addLine(to: CGPoint(x: 9.5, y: 14))
        body.addCurve(to: CGPoint(x: 0, y: 25.5), control1: CGPoint(x: 9.3, y: 21.5), control2: CGPoint(x: 6, y: 25.5))
        body.addCurve(to: CGPoint(x: -9.5, y: 14), control1: CGPoint(x: -6, y: 25.5), control2: CGPoint(x: -9.3, y: 21.5))
        body.closeSubpath()
        let rim = CGPath(roundedRect: CGRect(x: -11, y: 11.5, width: 22, height: 4.6), cornerWidth: 2.3, cornerHeight: 2.3, transform: nil)
        // White sticker halo around all of it first, so no white line cuts between the pieces.
        c.addPath(handle); c.setStrokeColor(white); c.setLineWidth(2.6 + 4); c.strokePath()
        // With ⇧: a small "1" pennant stuck in the basket, its pole going down inside behind the rim.
        let pole = CGMutablePath(), pennant = CGMutablePath()
        if flag {
            // Leaning out to the right, so the claw holding the handle never covers it.
            pole.move(to: CGPoint(x: 5, y: 17)); pole.addLine(to: CGPoint(x: 16, y: -7))
            pennant.move(to: CGPoint(x: 16, y: -7))
            pennant.addQuadCurve(to: CGPoint(x: 32, y: 0.5), control: CGPoint(x: 25, y: -5))
            pennant.addQuadCurve(to: CGPoint(x: 11.4, y: 5), control: CGPoint(x: 23, y: 5))
            pennant.closeSubpath()
        }
        let halo: [CGPath] = snips + [body, rim, CGPath(ellipseIn: CGRect(x: -8.6, y: 8.2, width: 17.2, height: 5.6), transform: nil)] + (flag ? [pole, pennant] : [])
        for path in halo {
            c.addPath(path); c.setStrokeColor(white); c.setLineWidth(line + 4); c.strokePath()
            c.addPath(path); c.setFillColor(white); c.fillPath()
        }
        c.addPath(handle); c.setStrokeColor(black); c.setLineWidth(2.6); c.strokePath()
        if flag {
            c.addPath(pole); c.setStrokeColor(black); c.setLineWidth(2.4); c.strokePath()
            c.addPath(pennant); c.setFillColor(pennantYellow); c.fillPath()
            c.addPath(pennant); c.setStrokeColor(black); c.setLineWidth(2.2); c.strokePath()
            c.setLineWidth(2.8); c.setLineCap(.round); c.setLineJoin(.round)
            c.move(to: CGPoint(x: 20.6, y: -0.6)); c.addLine(to: CGPoint(x: 23, y: -2)); c.addLine(to: CGPoint(x: 23, y: 3.6)); c.strokePath()
        }
        // The basket's open top, seen a little from above: dark inside, so an empty basket reads as empty.
        let mouth = CGPath(ellipseIn: CGRect(x: -8.6, y: 8.2, width: 17.2, height: 5.6), transform: nil)
        c.addPath(mouth); c.setFillColor(wickerDark); c.fillPath()
        c.addPath(mouth); c.setStrokeColor(black); c.setLineWidth(2); c.strokePath()
        for snip in snips {
            c.addPath(snip); c.setFillColor(white); c.fillPath()
            c.addPath(snip); c.setStrokeColor(black); c.setLineWidth(1.8); c.strokePath()
        }
        c.addPath(body); c.setFillColor(wicker); c.fillPath()
        // The weave: staggered little stitches, like woven reeds.
        c.saveGState()
        c.addPath(body); c.clip()
        c.setStrokeColor(wickerDark); c.setLineWidth(1.5); c.setLineCap(.round)
        for (row, y) in [CGFloat(18.5), 22.5].enumerated() {
            var x: CGFloat = row == 0 ? -8 : -10.5
            while x < 10 {
                c.move(to: CGPoint(x: x, y: y - 1.3)); c.addLine(to: CGPoint(x: x + 2.2, y: y + 1.3))
                x += 5
            }
        }
        c.strokePath()
        c.restoreGState()
        c.addPath(body); c.setStrokeColor(black); c.setLineWidth(line); c.strokePath()
        c.addPath(rim); c.setFillColor(wickerLight); c.fillPath()
        c.addPath(rim); c.setStrokeColor(black); c.setLineWidth(2.4); c.strokePath()
    }

    /// The "1" pennant stuck upright in the ground to the right of a dozing crab, below its z's.
    private static func drawPlantedPennant(in c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        let pole = CGMutablePath()
        pole.move(to: CGPoint(x: 64, y: 57.5)); pole.addLine(to: CGPoint(x: 66.5, y: 29))
        let flag = CGMutablePath()
        flag.move(to: CGPoint(x: 66.5, y: 29))
        flag.addQuadCurve(to: CGPoint(x: 84, y: 35.5), control: CGPoint(x: 76, y: 30.5))
        flag.addQuadCurve(to: CGPoint(x: 65.6, y: 42), control: CGPoint(x: 75, y: 41.5))
        flag.closeSubpath()
        c.addPath(pole); c.setStrokeColor(white); c.setLineWidth(2.4 + 4); c.strokePath()
        c.addPath(flag); c.setStrokeColor(white); c.setLineWidth(2.2 + 4); c.strokePath()
        c.addPath(pole); c.setStrokeColor(black); c.setLineWidth(2.4); c.strokePath()
        c.addPath(flag); c.setFillColor(pennantYellow); c.fillPath()
        c.addPath(flag); c.setStrokeColor(black); c.setLineWidth(2.2); c.strokePath()
        c.setStrokeColor(black); c.setLineWidth(2.8); c.setLineCap(.round); c.setLineJoin(.round)
        c.move(to: CGPoint(x: 70.6, y: 33.4)); c.addLine(to: CGPoint(x: 73.2, y: 31.8)); c.addLine(to: CGPoint(x: 73.2, y: 39.2)); c.strokePath()
    }

    /// Something drawn as a sticker (white halo, then black outline over `fill`).
    private static func sticker(_ path: CGPath, fill: CGColor?, outline: CGFloat = 2.2, in c: CGContext) {
        c.addPath(path); c.setStrokeColor(white); c.setLineWidth(outline + 4); c.strokePath()
        if let fill { c.addPath(path); c.setFillColor(fill); c.fillPath() }
        c.addPath(path); c.setStrokeColor(black); c.setLineWidth(outline); c.strokePath()
    }

    private static func drawExtra(_ extra: CrabCursor.Extra, in c: CGContext) {
        switch extra {
        case .none: break
        case .zzz(let frame):
            func z(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> CGPath {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + s, y: y))
                p.addLine(to: CGPoint(x: x, y: y + s)); p.addLine(to: CGPoint(x: x + s, y: y + s))
                return p
            }
            let lift = CGFloat(frame) * 2
            sticker(z(47, 15 - lift, 4.5), fill: nil, outline: 2, in: c)
            if frame > 0 { sticker(z(54, 6 - lift / 2, 6), fill: nil, outline: 2, in: c) }
        case .bubble(let frame):
            let spots = [(CGPoint(x: 51, y: 20), CGFloat(2.6)), (CGPoint(x: 54, y: 12), 3.2), (CGPoint(x: 56, y: 4.5), 3.8)]
            let (ctr, r) = spots[min(max(frame, 0), 2)]
            sticker(CGPath(ellipseIn: CGRect(x: ctr.x - r, y: ctr.y - r, width: 2 * r, height: 2 * r), transform: nil),
                    fill: CGColor(srgbRed: 0.85, green: 0.95, blue: 1, alpha: 1), outline: 1.8, in: c)
        case .hi:
            // Hand-drawn strokes like the z's, beside the crab's raised claw, big enough to read at cursor size.
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 69, y: 1)); p.addLine(to: CGPoint(x: 69, y: 19))                        // h stem
            p.move(to: CGPoint(x: 69, y: 11.5)); p.addQuadCurve(to: CGPoint(x: 76.5, y: 12), control: CGPoint(x: 73, y: 6.5))
            p.addLine(to: CGPoint(x: 76.5, y: 19))                                                         // h arch
            p.move(to: CGPoint(x: 82, y: 10)); p.addLine(to: CGPoint(x: 82, y: 19))                       // i
            p.move(to: CGPoint(x: 88, y: 1)); p.addLine(to: CGPoint(x: 88, y: 12.5))                      // !
            sticker(p, fill: nil, outline: 2.8, in: c)
            for dot in [CGPoint(x: 82, y: 4.5), CGPoint(x: 88, y: 18)] {
                let r: CGFloat = 1.9
                sticker(CGPath(ellipseIn: CGRect(x: dot.x - r, y: dot.y - r, width: 2 * r, height: 2 * r), transform: nil),
                        fill: black, outline: 0.8, in: c)
            }
        case .scrap:
            // A little torn-off page with two lines of "text", sticking out of the shut claw's mouth.
            c.saveGState()
            c.translateBy(x: 8, y: 9); c.rotate(by: -0.55)
            let page = CGPath(roundedRect: CGRect(x: -6.5, y: -4.5, width: 13, height: 9), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            sticker(page, fill: white, outline: 1.8, in: c)
            c.setStrokeColor(black); c.setLineWidth(1.4)
            c.move(to: CGPoint(x: -3.6, y: -1.4)); c.addLine(to: CGPoint(x: 3.6, y: -1.4))
            c.move(to: CGPoint(x: -3.6, y: 1.6)); c.addLine(to: CGPoint(x: 1.6, y: 1.6))
            c.strokePath()
            c.restoreGState()
        }
    }

    private static func drawEye(_ eyes: CrabCursor.Eyes, at e: CGPoint, left: Bool, in c: CGContext) {
        let white = CGRect(x: e.x - 5, y: e.y - 5.5, width: 10, height: 11)
        func pupil(_ dx: Int, _ dy: Int, size: CGFloat = 1, shift: CGFloat = 1.7) {
            let length = hypot(CGFloat(dx), CGFloat(dy))
            let ox = length > 0 ? CGFloat(dx) / length * shift : 0
            let oy = length > 0 ? CGFloat(dy) / length * shift : 0
            c.setFillColor(black)
            c.fillEllipse(in: CGRect(x: e.x + ox - 2.6 * size, y: e.y + oy - 2.8 * size, width: 5.2 * size, height: 5.6 * size))
        }
        func happy() {
            c.move(to: CGPoint(x: e.x - 3, y: e.y + 1.5)); c.addLine(to: CGPoint(x: e.x, y: e.y - 1.8))
            c.addLine(to: CGPoint(x: e.x + 3, y: e.y + 1.5))
            c.setStrokeColor(black); c.setLineWidth(2.2); c.strokePath()
        }
        /// A coral lid over the top of the eye, down to `outer` / `inner` (y at the outer and inner edge).
        func lid(outer: CGFloat, inner: CGFloat) {
            let outerX = left ? white.minX - 1 : white.maxX + 1
            let innerX = left ? white.maxX + 1 : white.minX - 1
            c.saveGState()
            c.addEllipse(in: white); c.clip()
            let p = CGMutablePath()
            p.move(to: CGPoint(x: outerX, y: white.minY - 1)); p.addLine(to: CGPoint(x: innerX, y: white.minY - 1))
            p.addLine(to: CGPoint(x: innerX, y: inner)); p.addLine(to: CGPoint(x: outerX, y: outer)); p.closeSubpath()
            c.addPath(p); c.setFillColor(coral); c.fillPath()
            c.move(to: CGPoint(x: outerX, y: outer)); c.addLine(to: CGPoint(x: innerX, y: inner))
            c.setStrokeColor(black); c.setLineWidth(2.2); c.strokePath()
            c.restoreGState()
            c.addEllipse(in: white); c.setStrokeColor(black); c.setLineWidth(line); c.strokePath()
        }
        switch eyes {
        case .look(let dx, let dy):
            pupil(dx, dy)
        case .blink:
            // Lids closed: a coral cover with a black lash line.
            c.addEllipse(in: white); c.setFillColor(coral); c.fillPath()
            c.addEllipse(in: white); c.setStrokeColor(black); c.setLineWidth(line); c.strokePath()
            c.move(to: CGPoint(x: e.x - 3.2, y: e.y + 0.5)); c.addLine(to: CGPoint(x: e.x + 3.2, y: e.y + 0.5))
            c.setLineWidth(2.2); c.strokePath()
        case .happy:
            happy()
        case .wide:
            pupil(0, 0, size: 0.62)
        case .focused(let dx, let dy):
            pupil(dx, dy)
            lid(outer: e.y - 1.2, inner: e.y - 1.2)
        case .sleepy:
            pupil(0, 1, shift: 2)
            lid(outer: e.y + 1, inner: e.y + 1)
        case .sad:
            pupil(0, 1)
            lid(outer: e.y - 0.5, inner: e.y - 4.5)
        case .wink:
            if left { pupil(-1, -1) } else { happy() }
        }
    }
}
