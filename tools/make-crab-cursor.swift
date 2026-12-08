// Draws SnipSnip's crab cursor in two poses (claw open / snipped shut)
// and writes 1x/2x/3x PNGs into the asset catalog.
//
//   swift tools/make-crab-cursor.swift [preview.png]
//
// Drawn on a 64-unit grid, y pointing down; the cursor is 32 × 32 points.
// The aiming point (hot spot) is the mouth of the big claw: see CrabCursor.hotSpot.
import AppKit

let grid: CGFloat = 64
let coral = CGColor(srgbRed: 1.0, green: 0.36, blue: 0.27, alpha: 1)
let black = CGColor(gray: 0.05, alpha: 1)
let white = CGColor(gray: 1, alpha: 1)

let line: CGFloat = 3.0          // black outline
let halo: CGFloat = line + 5.0   // white sticker outline behind it

/// A claw: a round mitten with a V-shaped mouth facing `facing` (radians), open by `open` radians.
func claw(center c: CGPoint, radius r: CGFloat, facing: CGFloat, open: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: c)
    p.addArc(center: c, radius: r, startAngle: facing + open / 2, endAngle: facing - open / 2 + 2 * .pi, clockwise: false)
    p.closeSubpath()
    return p
}

func crab(open: Bool) -> [(CGPath, fill: CGColor?)] {
    var parts: [(CGPath, fill: CGColor?)] = []
    let legs = CGMutablePath()
    for (a, b) in [((29.0, 50.0), (23.0, 58.0)), ((38.0, 52.0), (36.0, 60.0)), ((49.0, 50.0), (54.0, 57.0))] {
        legs.move(to: CGPoint(x: a.0, y: a.1)); legs.addLine(to: CGPoint(x: b.0, y: b.1))
    }
    parts.append((legs, nil))
    // Arms to the claws.
    let arms = CGMutablePath()
    arms.move(to: CGPoint(x: 28, y: 40)); arms.addLine(to: CGPoint(x: 20, y: 27))
    arms.move(to: CGPoint(x: 50, y: 39)); arms.addLine(to: CGPoint(x: 54, y: 34))
    parts.append((arms, nil))
    // Body.
    parts.append((CGPath(ellipseIn: CGRect(x: 23, y: 33, width: 32, height: 20), transform: nil), coral))
    // Small claw on the right.
    parts.append((claw(center: CGPoint(x: 55.5, y: 31), radius: 6, facing: -.pi / 2.6, open: open ? 0.9 : 0.25), coral))
    // Big claw, mouth facing up-left: that's where you aim.
    parts.append((claw(center: CGPoint(x: 17, y: 19), radius: 11.5, facing: -.pi * 0.75, open: open ? 0.75 : 0.12), coral))
    // Eyes on top of the body.
    for x in [33.0, 44.0] {
        parts.append((CGPath(ellipseIn: CGRect(x: x - 5, y: 23, width: 10, height: 11), transform: nil), white))
    }
    return parts
}

func draw(open: Bool, in c: CGContext) {
    c.setLineCap(.round); c.setLineJoin(.round)
    let parts = crab(open: open)
    // 1. White sticker outline around everything.
    for (path, fill) in parts {
        c.addPath(path); c.setStrokeColor(white); c.setLineWidth(halo); c.strokePath()
        if fill != nil { c.addPath(path); c.setFillColor(white); c.fillPath() }
    }
    // 2. Fills, then black outlines, part by part (later parts sit on top).
    for (path, fill) in parts {
        if let fill { c.addPath(path); c.setFillColor(fill); c.fillPath() }
        c.addPath(path); c.setStrokeColor(black); c.setLineWidth(line); c.strokePath()
    }
    // Pupils, looking up-left towards the aim.
    c.setFillColor(black)
    for x in [32.0, 43.0] { c.fillEllipse(in: CGRect(x: x - 2.6, y: 25.2, width: 5.2, height: 5.6)) }
    // Smile.
    c.setStrokeColor(black); c.setLineWidth(2.4)
    c.addArc(center: CGPoint(x: 39, y: 41), radius: 4, startAngle: 0.35, endAngle: .pi - 0.35, clockwise: false)
    c.strokePath()
}

func png(open: Bool, pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    let c = ctx.cgContext
    c.translateBy(x: 0, y: CGFloat(pixels)); c.scaleBy(x: CGFloat(pixels) / grid, y: -CGFloat(pixels) / grid)
    draw(open: open, in: c)
    return rep.representation(using: .png, properties: [:])!
}

let assets = "Peel/Assets.xcassets"
for (name, open) in [("CrabOpen", true), ("CrabShut", false)] {
    let dir = "\(assets)/\(name).imageset"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    var images: [String] = []
    for scale in 1...3 {
        let file = "\(name)@\(scale)x.png"
        try! png(open: open, pixels: 32 * scale).write(to: URL(fileURLWithPath: "\(dir)/\(file)"))
        images.append(#"{ "filename" : "\#(file)", "idiom" : "universal", "scale" : "\#(scale)x" }"#)
    }
    let json = #"{ "images" : [ \#(images.joined(separator: ", ")) ], "info" : { "author" : "xcode", "version" : 1 } }"#
    try! json.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
}

// Optional preview sheet: both poses big, and at real size on white and dark.
if CommandLine.arguments.count > 1 {
    let W = 760, H = 330
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, open) in [true, false].enumerated() {
        let big = NSImage(data: png(open: open, pixels: 256))!
        big.draw(in: NSRect(x: 20 + i * 270, y: 54, width: 256, height: 256))
        for (j, bg) in [NSColor.white, NSColor(white: 0.15, alpha: 1)].enumerated() {
            let box = NSRect(x: 560 + j * 90, y: 200 - i * 110, width: 70, height: 70)
            bg.setFill(); NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
            NSImage(data: png(open: open, pixels: 64))!.draw(in: NSRect(x: box.midX - 16, y: box.midY - 16, width: 32, height: 32))
        }
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
