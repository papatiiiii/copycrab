// Crabby artwork: © 2026 Thomas Bossee, all rights reserved. Not covered by the MIT licence (see LICENSE).
// Collect mode's menu bar icon: the same crab, its right claw lowered and holding a little basket by the handle.
// Variant of tools/make-menu-bar-icon.swift (CX CY BW: where the basket hangs and how wide; defaults are the shipped look).
//
//   swift tools/make-menu-bar-basket.swift [preview.png]
//
// Based on: Draws Copycrab's menu bar icon: a cute crab (claws up, four legs, eyes on stalks above the shell, a smile cut out),
// and writes the 1x/2x/3x template PNGs into the asset catalog.
// (The puffy shell alternative lives in tools/make-menu-bar-shell.swift.)
//
//   swift tools/make-menu-bar-icon.swift [preview.png]
//
// Drawn on a 36-unit grid (y down), cropped tight and made 16 pt tall to sit with other menu bar icons.
import AppKit

let output = "Copycrab/Assets.xcassets/MenuBarBasket.imageset"
let env = ProcessInfo.processInfo.environment
let clawX = CGFloat(Double(env["CX"] ?? "32.6")!), clawY = CGFloat(Double(env["CY"] ?? "11.6")!), basketW = CGFloat(Double(env["BW"] ?? "10")!)
let heightPoints: CGFloat = 16

func claw(_ c: CGContext, _ ctr: CGPoint, _ r: CGFloat, facing: CGFloat, open: CGFloat) {
    let p = CGMutablePath()
    p.move(to: ctr); p.addArc(center: ctr, radius: r, startAngle: facing + open / 2, endAngle: facing - open / 2 + 2 * .pi, clockwise: false); p.closeSubpath()
    c.addPath(p); c.fillPath()
}

/// Set SYMMETRIC=1 to draw both claws down (for comparison).
let raised = ProcessInfo.processInfo.environment["SYMMETRIC"] == nil

func drawCrab(_ c: CGContext) {
    c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))
    c.setLineCap(.round); c.setLineJoin(.round)
    for m in [CGFloat(1), -1] {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 18 + (x - 18) * m, y: y) }
        // Claw: round with a V opening up and slightly inward. Set wide, so the eyes get room.
        let facing: CGFloat = m == 1 ? -.pi / 2 + 0.55 : -.pi / 2 - 0.55
        if m == 1 && raised {
            // The left claw is bigger and raised high, like the app icon's crab holding up its note.
            c.setLineWidth(2.5)
            c.move(to: pt(8.5, 18.5)); c.addQuadCurve(to: pt(4.2, 11.3), control: pt(1.8, 17)); c.strokePath()
            claw(c, pt(4.8, 8.6), 5.1, facing: facing, open: 0.9)
        } else {
            c.setLineWidth(2.3)
            c.move(to: pt(8.5, 19)); c.addQuadCurve(to: pt(3.6, 13.5), control: pt(2.2, 19.6)); c.strokePath()
            claw(c, pt(3.9, 11.4), 4.1, facing: facing, open: 0.85)
        }
        // Two legs a side, short and a little chunky.
        c.setLineWidth(2.2)
        c.move(to: pt(9, 23)); c.addQuadCurve(to: pt(3.8, 28.2), control: pt(4.2, 23.6)); c.strokePath()
        c.move(to: pt(11.5, 25.5)); c.addQuadCurve(to: pt(8.6, 31), control: pt(8.6, 26.6)); c.strokePath()
    }
    // Eyes on stalks, close together above the middle of the shell, clear of the claws.
    for x in [CGFloat(15.4), 20.6] {
        c.setLineWidth(1.7)
        c.move(to: CGPoint(x: x + (x < 18 ? 0.3 : -0.3), y: 15.5)); c.addLine(to: CGPoint(x: x, y: 11.5)); c.strokePath()
        c.fillEllipse(in: CGRect(x: x - 2, y: 7.6, width: 4, height: 4.4))
    }
    // The basket, hanging from the claw: handle arch into the claw's mouth, a round-bottomed tub, one woven band.
    do {
        let top = clawY - 0.5, rim = clawY + 7, half = basketW / 2, depth: CGFloat = 4.4
        let tub = CGMutablePath()
        tub.move(to: CGPoint(x: clawX - half, y: rim))
        tub.addLine(to: CGPoint(x: clawX + half, y: rim))
        tub.addLine(to: CGPoint(x: clawX + half - 1.2, y: rim + depth))
        tub.addQuadCurve(to: CGPoint(x: clawX - half + 1.2, y: rim + depth), control: CGPoint(x: clawX, y: rim + depth + 1))
        tub.closeSubpath()
        // A clear gap round the tub, so it reads apart from the crab's legs.
        c.setBlendMode(.clear); c.addPath(tub); c.setLineWidth(2.6); c.strokePath(); c.setBlendMode(.normal)
        c.setLineWidth(1.5)
        c.move(to: CGPoint(x: clawX - 3.6, y: rim + 0.5))
        c.addCurve(to: CGPoint(x: clawX + 3.6, y: rim + 0.5), control1: CGPoint(x: clawX - 3.8, y: top - 1.6), control2: CGPoint(x: clawX + 3.8, y: top - 1.6))
        c.strokePath()
        c.addPath(tub); c.fillPath()
        c.setBlendMode(.clear); c.setLineWidth(1.1)
        c.move(to: CGPoint(x: clawX - half, y: rim + 2)); c.addLine(to: CGPoint(x: clawX + half, y: rim + 2)); c.strokePath()
        c.setBlendMode(.normal)
    }
    // A wide, round dome of a shell, like the chunky app icon crab.
    c.fillEllipse(in: CGRect(x: 6.3, y: 14, width: 23.4, height: 13.6))
    do {
        c.setBlendMode(.clear)
        c.setLineWidth(1.8)
        c.addArc(center: CGPoint(x: 18, y: 18.2), radius: 3.6, startAngle: 0.55, endAngle: .pi - 0.55, clockwise: false); c.strokePath()
        c.setBlendMode(.normal)
    }
}


/// The artwork's bounds on the grid.
let bounds = raised ? CGRect(x: -0.8, y: 3.3, width: max(37.4, clawX + basketW / 2 + 2.0 + 0.8), height: 28.9) : CGRect(x: -0.6, y: 7, width: 37.2, height: 25.2)
let widthPoints = (heightPoints * bounds.width / bounds.height).rounded(.up)

func draw(_ c: CGContext, pxHeight: CGFloat, pxWidth: CGFloat) {
    let unit = pxHeight / bounds.height
    c.translateBy(x: 0, y: pxHeight); c.scaleBy(x: unit, y: -unit)    // y down
    c.translateBy(x: -bounds.minX + (pxWidth / unit - bounds.width) / 2, y: -bounds.minY)
    drawCrab(c)
}

func image(scale: CGFloat) -> CGImage {
    let w = Int(widthPoints * scale), h = Int(heightPoints * scale)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, pxHeight: CGFloat(h), pxWidth: CGFloat(w))
    return c.makeImage()!
}

for (name, scale) in [("MenuBarBasket.png", 1), ("MenuBarBasket@2x.png", 2), ("MenuBarBasket@3x.png", 3)] {
    let png = NSBitmapImageRep(cgImage: image(scale: CGFloat(scale))).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(output)/\(name)"))
}
print("Wrote a basket \(Int(widthPoints)) × \(Int(heightPoints)) pt menu bar icon to \(output)")

// Optional preview: large, plus real size (2x) on a light and a dark 24 pt menu bar.
if CommandLine.arguments.count > 1 {
    let W = 520, H = 220
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    func tinted(_ img: CGImage, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: img.width, height: img.height), flipped: false) { r in
            NSGraphicsContext.current!.cgContext.clip(to: r, mask: img); color.setFill(); r.fill(); return true
        }
    }
    let big = image(scale: 8)
    tinted(big, .black).draw(in: NSRect(x: 20, y: 20, width: CGFloat(big.width) / 1.1, height: CGFloat(big.height) / 1.1))
    for (j, dark) in [false, true].enumerated() {
        let strip = NSRect(x: 310, y: 120 - j * 70, width: 190, height: 48)   // 24 pt bar at 2x
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSBezierPath(rect: strip).fill()
        let small = image(scale: 2)
        tinted(small, dark ? .white : .black).draw(in: NSRect(x: strip.midX - CGFloat(small.width) / 2, y: strip.midY - CGFloat(small.height) / 2,
                                                              width: CGFloat(small.width), height: CGFloat(small.height)))
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
