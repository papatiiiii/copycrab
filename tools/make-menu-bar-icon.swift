// Draws SnipSnip's menu bar icon: the cursor crab as a silhouette (big claw up, round eyes cut out),
// and writes the 1x/2x/3x template PNGs into the asset catalog.
// (The puffy shell alternative lives in tools/make-menu-bar-shell.swift.)
//
//   swift tools/make-menu-bar-icon.swift [preview.png]
//
// Drawn on the 1x pixel grid (y down), 24 × 16 pt, to sit with other menu bar icons.
import AppKit

let output = "Peel/Assets.xcassets/MenuBarIcon.imageset"
let heightPoints: CGFloat = 16

func claw(_ c: CGContext, _ ctr: CGPoint, _ r: CGFloat, facing: CGFloat, open: CGFloat) {
    let p = CGMutablePath()
    p.move(to: ctr); p.addArc(center: ctr, radius: r, startAngle: facing + open / 2, endAngle: facing - open / 2 + 2 * .pi, clockwise: false); p.closeSubpath()
    c.addPath(p); c.fillPath()
}

/// The cursor crab's pose as a solid silhouette, drawn straight on the 1x pixel grid
/// (1 unit = 1 pt, 16 tall) so the eyes stay crisp: big claw raised at the top left,
/// a little one on the right, two round eyes with pupils looking up at the big claw.
func drawCrab(_ c: CGContext) {
    c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))
    c.setLineCap(.round); c.setLineJoin(.round)
    let eyes = [CGPoint(x: 9.5, y: 8.5), CGPoint(x: 15.5, y: 8.5)]
    func disc(_ p: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r) }

    // Claws, then a clear gap around the eyes so they don't melt into them.
    claw(c, CGPoint(x: 4, y: 4), 3.8, facing: -.pi * 0.75, open: 0.95)
    claw(c, CGPoint(x: 21.2, y: 6.2), 2.4, facing: -.pi / 2.3, open: 1.0)
    c.setBlendMode(.clear)
    for e in eyes { c.fillEllipse(in: disc(e, 4.5)) }
    c.setBlendMode(.normal)
    // Arms down to the body.
    c.setLineWidth(1.6)
    c.move(to: CGPoint(x: 4.6, y: 7)); c.addQuadCurve(to: CGPoint(x: 6.5, y: 11.5), control: CGPoint(x: 4.4, y: 10)); c.strokePath()
    c.move(to: CGPoint(x: 21, y: 8.5)); c.addLine(to: CGPoint(x: 19.3, y: 11)); c.strokePath()
    // Legs, two a side.
    c.setLineWidth(1.45)
    for m in [CGFloat(1), -1] {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12.5 + (x - 12.5) * m, y: y) }
        c.move(to: pt(7.5, 13.2)); c.addQuadCurve(to: pt(4.8, 15.3), control: pt(5.4, 13.3)); c.strokePath()
        c.move(to: pt(10, 14)); c.addQuadCurve(to: pt(8.6, 15.4), control: pt(8.6, 14.2)); c.strokePath()
    }
    // Body, and the eyes' dark rims on top of it.
    c.fillEllipse(in: CGRect(x: 5, y: 7.5, width: 15, height: 7))
    for e in eyes { c.fillEllipse(in: disc(e, 3.5)) }
    // Eye whites cut out, pupils looking up-left at the big claw.
    c.setBlendMode(.clear)
    for e in eyes { c.fillEllipse(in: disc(e, 2.5)) }
    c.setBlendMode(.normal)
    for e in eyes { c.fillEllipse(in: CGRect(x: e.x - 1.5, y: e.y - 1.5, width: 2, height: 2)) }
    // Smile, cut out.
    c.setBlendMode(.clear); c.setLineWidth(1.1)
    c.addArc(center: CGPoint(x: 12.5, y: 11.2), radius: 1.7, startAngle: 0.45, endAngle: .pi - 0.45, clockwise: false); c.strokePath()
    c.setBlendMode(.normal)
}


/// The artwork's bounds on the grid.
let bounds = CGRect(x: 0, y: 0, width: 24, height: 16)
let widthPoints = (heightPoints * bounds.width / bounds.height).rounded()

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

for (name, scale) in [("MenuBarIcon.png", 1), ("MenuBarIcon@2x.png", 2), ("MenuBarIcon@3x.png", 3)] {
    let png = NSBitmapImageRep(cgImage: image(scale: CGFloat(scale))).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(output)/\(name)"))
}
print("Wrote a \(Int(widthPoints)) × \(Int(heightPoints)) pt menu bar icon to \(output)")

// Optional preview: large, plus real size (2x) on a light and a dark 24 pt menu bar.
if CommandLine.arguments.count > 1 {
    let W = 460, H = 220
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
        let strip = NSRect(x: 250, y: 120 - j * 70, width: 190, height: 48)   // 24 pt bar at 2x
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSBezierPath(rect: strip).fill()
        let small = image(scale: 2)
        tinted(small, dark ? .white : .black).draw(in: NSRect(x: strip.midX - CGFloat(small.width) / 2, y: strip.midY - CGFloat(small.height) / 2,
                                                              width: CGFloat(small.width), height: CGFloat(small.height)))
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
