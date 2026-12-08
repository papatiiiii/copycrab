// Draws SnipSnip's menu bar icon: a puffy, happy scallop shell (dot eyes and a smile cut out),
// and writes the 1x/2x/3x template PNGs into the asset catalog.
//
//   swift tools/make-menu-bar-icon.swift [preview.png]
//
// Geometry is on a 36-unit grid (y down); the area x 4.5…31.5, y 4.5…31.5 fills the 18 pt canvas.
import AppKit

let canvas: CGFloat = 18
let output = "Peel/Assets.xcassets/MenuBarIcon.imageset"
let viewOrigin: CGFloat = 4.5, viewSize: CGFloat = 27

/// Three round, puffy bumps on top, narrowing down to the hinge.
func shellPath() -> CGPath {
    let corners = [CGPoint(x: 6.13, y: 17.54), CGPoint(x: 13.55, y: 12.65), CGPoint(x: 22.45, y: 12.65), CGPoint(x: 29.87, y: 17.54)]
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 16.40, y: 27.50))
    p.addLine(to: corners[0])
    for i in 0..<3 {
        let p0 = corners[i], p1 = corners[i + 1]
        // Each bump is a half circle over its chord, bulging outward.
        let centre = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
        let r = hypot(p1.x - p0.x, p1.y - p0.y) / 2
        p.addArc(center: centre, radius: r,
                 startAngle: atan2(p0.y - centre.y, p0.x - centre.x),
                 endAngle: atan2(p1.y - centre.y, p1.x - centre.x), clockwise: false)
    }
    p.addLine(to: CGPoint(x: 19.60, y: 27.50))
    p.closeSubpath()
    return p
}

func draw(_ c: CGContext, px: CGFloat) {
    let unit = px / viewSize
    c.translateBy(x: 0, y: px); c.scaleBy(x: unit, y: -unit)    // y down
    c.translateBy(x: -viewOrigin, y: -viewOrigin)
    c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))
    c.setLineCap(.round); c.setLineJoin(.round)

    c.addPath(shellPath()); c.fillPath()
    // Hinge "ears": a rounded bar.
    c.addPath(CGPath(roundedRect: CGRect(x: 12, y: 26, width: 12, height: 3.4), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
    c.fillPath()

    // The face is cut out of the shell.
    c.setBlendMode(.clear)
    for x in [14.4, 21.6] as [CGFloat] {
        c.fillEllipse(in: CGRect(x: x - 1.6, y: 18.6 - 1.6, width: 3.2, height: 3.2))
    }
    c.setLineWidth(1.5)
    c.move(to: CGPoint(x: 15.9, y: 21.6)); c.addQuadCurve(to: CGPoint(x: 20.1, y: 21.6), control: CGPoint(x: 18, y: 23.8))
    c.strokePath()
}

func image(px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, px: CGFloat(px))
    return c.makeImage()!
}

for (name, scale) in [("MenuBarIcon.png", 1), ("MenuBarIcon@2x.png", 2), ("MenuBarIcon@3x.png", 3)] {
    let png = NSBitmapImageRep(cgImage: image(px: Int(canvas) * scale)).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(output)/\(name)"))
}
print("Wrote the menu bar icon to \(output)")

// Optional preview: large, plus real size on a light and a dark menu bar.
if CommandLine.arguments.count > 1 {
    let W = 420, H = 200
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    func tinted(_ img: CGImage, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: img.width, height: img.height), flipped: false) { r in
            NSGraphicsContext.current!.cgContext.clip(to: r, mask: img); color.setFill(); r.fill(); return true
        }
    }
    tinted(image(px: 320), .black).draw(in: NSRect(x: 20, y: 20, width: 160, height: 160))
    for (j, dark) in [false, true].enumerated() {
        let strip = NSRect(x: 210, y: 110 - j * 70, width: 190, height: 48)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSBezierPath(roundedRect: strip, xRadius: 8, yRadius: 8).fill()
        tinted(image(px: 36), dark ? .white : .black).draw(in: NSRect(x: strip.midX - 18, y: strip.midY - 18, width: 36, height: 36))
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
