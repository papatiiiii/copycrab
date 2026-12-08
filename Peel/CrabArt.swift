import AppKit

/// SnipSnip's capture cursor: a little crab whose big claw snips. You aim with the claw's mouth.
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
        /// A hat or shades, depending on the date (see Outfit).
        var outfit: Outfit = .none
    }

    static let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// Looking up-left at where you aim.
    static let restingEyes = Eyes.look(dx: -1, dy: -1)

    /// A pose as a sharp image at every screen scale.
    static func image(_ pose: Pose) -> NSImage {
        let image = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
        for scale in [1, 2, 3] { image.addRepresentation(CrabArt.bitmap(pose, scale: scale)) }
        return image
    }

    /// Where the big claw's mouth sits, in points from the image's top-left.
    private static let hotSpot = NSPoint(x: 4.5 + CrabArt.paddingPoints, y: 5.5 + CrabArt.paddingPoints)

    private static var cache: [Pose: NSCursor] = [:]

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
    static let coral = CGColor(srgbRed: 1.0, green: 0.36, blue: 0.27, alpha: 1)
    static let black = CGColor(gray: 0.05, alpha: 1)
    static let white = CGColor(gray: 1, alpha: 1)
    static let line: CGFloat = 3.0          // black outline
    static let halo: CGFloat = line + 5.0   // white sticker outline behind it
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
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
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

    private static func parts(clawOpen open: Bool, step: Int, pawUp: Bool, sitting: Bool) -> [(CGPath, fill: CGColor?)] {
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
        } else if pawUp {
            arms.move(to: CGPoint(x: 50, y: 39)); arms.addQuadCurve(to: CGPoint(x: 55, y: 26), control: CGPoint(x: 57, y: 35))
        } else {
            arms.move(to: CGPoint(x: 50, y: 39)); arms.addLine(to: CGPoint(x: 52.5, y: 34))
        }
        parts.append((arms, nil))
        let drop: CGFloat = sitting ? sitDrop : 0
        parts.append((CGPath(ellipseIn: CGRect(x: 23, y: 33 + drop, width: 32, height: 20), transform: nil), coral))
        let paw = sitting ? CGPoint(x: 55, y: 49) : pawUp ? CGPoint(x: 55.5, y: 21.5) : CGPoint(x: 53.5, y: 31)
        let pawFacing: CGFloat = sitting ? -.pi / 5 : pawUp ? -.pi / 2 : -.pi / 2.6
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

    static func draw(_ pose: CrabCursor.Pose, in c: CGContext) {
        let eyes = pose.eyes
        c.setLineCap(.round); c.setLineJoin(.round)
        let parts = parts(clawOpen: pose.clawOpen, step: pose.step, pawUp: pose.pawUp, sitting: pose.sitting)
        // White sticker outline around everything.
        for (index, (path, fill)) in parts.enumerated() {
            c.addPath(path); c.setStrokeColor(white); c.setLineWidth(index == 0 ? legWidth + 5 : halo); c.strokePath()
            if fill != nil { c.addPath(path); c.setFillColor(white); c.fillPath() }
        }
        // Fills, then black outlines, part by part (later parts sit on top).
        for (index, (path, fill)) in parts.enumerated() {
            if let fill { c.addPath(path); c.setFillColor(fill); c.fillPath() }
            // The legs (first part) are chunkier than the outlines.
            c.addPath(path); c.setStrokeColor(black); c.setLineWidth(index == 0 ? legWidth : line); c.strokePath()
        }

        // Eyes.
        let drop: CGFloat = pose.sitting ? sitDrop : 0
        for (i, e) in eyeCentres.enumerated() { drawEye(eyes, at: CGPoint(x: e.x, y: e.y + drop), left: i == 0, in: c) }

        // Mouth.
        c.setStrokeColor(black); c.setFillColor(black); c.setLineWidth(2.4)
        c.saveGState(); c.translateBy(x: 0, y: drop)
        switch pose.mouth {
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

        drawOutfit(pose.outfit, drop: drop, in: c)
        drawExtra(pose.extra, in: c)
    }

    private static func drawOutfit(_ outfit: Outfit, drop: CGFloat, in c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: 0, y: drop)
        switch outfit {
        case .none: return
        case .santaHat, .nightcap:
            let santa = outfit == .santaHat
            let cloth = santa ? CGColor(srgbRed: 0.86, green: 0.12, blue: 0.16, alpha: 1)
                              : CGColor(srgbRed: 0.42, green: 0.58, blue: 1, alpha: 1)
            // The cone, flopping over to the right; a nightcap flops further.
            let tip = santa ? CGPoint(x: 53, y: 9) : CGPoint(x: 56, y: 19)
            let cone = CGMutablePath()
            cone.move(to: CGPoint(x: 30, y: 19))
            cone.addQuadCurve(to: tip, control: santa ? CGPoint(x: 34, y: -3) : CGPoint(x: 35, y: -2))
            cone.addQuadCurve(to: CGPoint(x: 48, y: 19), control: santa ? CGPoint(x: 46, y: 8) : CGPoint(x: 47, y: 9))
            cone.closeSubpath()
            sticker(cone, fill: cloth, outline: 2.2, in: c)
            let brim = CGPath(roundedRect: CGRect(x: 28, y: 17, width: 22, height: 5.5), cornerWidth: 2.75, cornerHeight: 2.75, transform: nil)
            sticker(brim, fill: white, outline: 2, in: c)
            let r: CGFloat = 3.2
            sticker(CGPath(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r), transform: nil), fill: white, outline: 1.8, in: c)
        case .sunglasses:
            let lenses = CGMutablePath()
            for e in eyeCentres {
                lenses.addRoundedRect(in: CGRect(x: e.x - 5.8, y: e.y - 3.2, width: 11.6, height: 7.6), cornerWidth: 3, cornerHeight: 3)
            }
            sticker(lenses, fill: black, outline: 1.6, in: c)
            c.setStrokeColor(black); c.setLineWidth(2)
            c.move(to: CGPoint(x: eyeCentres[0].x + 5.8, y: eyeCentres[0].y - 1)); c.addLine(to: CGPoint(x: eyeCentres[1].x - 5.8, y: eyeCentres[1].y - 1))
            c.strokePath()
            // A glint.
            c.setStrokeColor(white); c.setLineWidth(1.3)
            for e in eyeCentres { c.move(to: CGPoint(x: e.x - 3.4, y: e.y - 0.6)); c.addLine(to: CGPoint(x: e.x - 1.6, y: e.y - 2)) }
            c.strokePath()
        }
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
