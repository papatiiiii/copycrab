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
    }

    static let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    /// Looking up-left at where you aim.
    static let restingEyes = Eyes.look(dx: -1, dy: -1)

    /// Where the big claw's mouth sits, in points from the image's top-left.
    private static let hotSpot = NSPoint(x: 4.5 + CrabArt.paddingPoints, y: 5.5 + CrabArt.paddingPoints)
    private static var cache: [String: NSCursor] = [:]

    /// `step`: 0 standing, 1 and 2 the two halves of a scuttle.
    static func cursor(clawOpen: Bool, eyes: Eyes, step: Int = 0) -> NSCursor {
        let key = "\(clawOpen)-\(eyes)-\(step)"
        if let cached = cache[key] { return cached }
        let image = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
        for scale in [1, 2, 3] {
            image.addRepresentation(CrabArt.bitmap(clawOpen: clawOpen, eyes: eyes, step: step, scale: scale))
        }
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        cache[key] = cursor
        return cursor
    }

    /// Turns a drag movement into a gaze direction.
    static func eyes(lookingAlong dx: CGFloat, _ dy: CGFloat) -> Eyes {
        guard hypot(dx, dy) > 0.5 else { return restingEyes }
        let angle = atan2(dy, dx)
        let step = Int((angle / (.pi / 4)).rounded())   // 8 directions
        let directions = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
        let (x, y) = directions[(step + 8) % 8]
        return .look(dx: x, dy: y)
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

    static func bitmap(clawOpen: Bool, eyes: CrabCursor.Eyes, step: Int = 0, scale: Int) -> NSBitmapImageRep {
        let pixels = Int(sizePoints) * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        let unit = CGFloat(scale) * 32 / grid     // pixels per grid unit
        c.translateBy(x: 0, y: CGFloat(pixels))
        c.scaleBy(x: unit, y: -unit)
        c.translateBy(x: paddingPoints * grid / 32, y: paddingPoints * grid / 32)
        draw(clawOpen: clawOpen, eyes: eyes, step: step, in: c)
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

    private static func parts(clawOpen open: Bool, step: Int) -> [(CGPath, fill: CGColor?)] {
        var parts: [(CGPath, fill: CGColor?)] = []
        // Four little legs, two a side, each a bent "elbow" curving out and down. Mirrored left/right.
        // While walking, one side steps (upper leg reaches out, lower leg tucks in) and then the other.
        let legs = CGMutablePath()
        for mirror in [CGFloat(1), -1] {
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 39 + (x - 39) * mirror, y: y) }
            let stepping = (step == 1 && mirror == 1) || (step == 2 && mirror == -1)
            if stepping {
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
        arms.move(to: CGPoint(x: 50, y: 39)); arms.addLine(to: CGPoint(x: 52.5, y: 34))
        parts.append((arms, nil))
        parts.append((CGPath(ellipseIn: CGRect(x: 23, y: 33, width: 32, height: 20), transform: nil), coral))
        parts.append((claw(center: CGPoint(x: 53.5, y: 31), radius: 6, facing: -.pi / 2.6, open: open ? 0.9 : 0.25), coral))
        // Big claw, mouth facing up-left: that's where you aim.
        parts.append((claw(center: CGPoint(x: 17, y: 19), radius: 11.5, facing: -.pi * 0.75, open: open ? 0.75 : 0.12), coral))
        for e in eyeCentres {
            let white: CGColor? = CrabArt.white
            parts.append((CGPath(ellipseIn: CGRect(x: e.x - 5, y: e.y - 5.5, width: 10, height: 11), transform: nil), white))
        }
        return parts
    }

    static func draw(clawOpen: Bool, eyes: CrabCursor.Eyes, step: Int = 0, in c: CGContext) {
        c.setLineCap(.round); c.setLineJoin(.round)
        let parts = parts(clawOpen: clawOpen, step: step)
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
        c.setFillColor(black); c.setStrokeColor(black)
        switch eyes {
        case .look(let dx, let dy):
            let shift = CGFloat(1.7)
            let length = hypot(CGFloat(dx), CGFloat(dy))
            let ox = length > 0 ? CGFloat(dx) / length * shift : 0
            let oy = length > 0 ? CGFloat(dy) / length * shift : 0
            for e in eyeCentres {
                c.fillEllipse(in: CGRect(x: e.x + ox - 2.6, y: e.y + oy - 2.8, width: 5.2, height: 5.6))
            }
        case .blink:
            // Lids closed: a coral cover with a black lash line.
            for e in eyeCentres {
                let lid = CGRect(x: e.x - 5, y: e.y - 5.5, width: 10, height: 11)
                c.addEllipse(in: lid); c.setFillColor(coral); c.fillPath()
                c.addEllipse(in: lid); c.setLineWidth(line); c.strokePath()
                c.move(to: CGPoint(x: e.x - 3.2, y: e.y + 0.5)); c.addLine(to: CGPoint(x: e.x + 3.2, y: e.y + 0.5))
                c.setLineWidth(2.2); c.strokePath()
            }
            c.setFillColor(black)
        case .happy:
            for e in eyeCentres {
                c.move(to: CGPoint(x: e.x - 3, y: e.y + 1.5))
                c.addLine(to: CGPoint(x: e.x, y: e.y - 1.8))
                c.addLine(to: CGPoint(x: e.x + 3, y: e.y + 1.5))
                c.setLineWidth(2.2); c.strokePath()
            }
        }

        // Smile.
        c.setStrokeColor(black); c.setLineWidth(2.4)
        c.addArc(center: CGPoint(x: 39, y: 41), radius: 4, startAngle: 0.35, endAngle: .pi - 0.35, clockwise: false)
        c.strokePath()
    }
}
