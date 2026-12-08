// Colour-picker menu bar icon drafts. Same tile as SnipSnip: 18pt canvas, 16pt squircle,
// with a glyph cut out (see-through). Run: swift drafts.swift sheet.png
import AppKit
import SwiftUI

typealias Glyph = (CGContext) -> Void   // draws in 18pt space, y down, blend mode already .clear
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func lines(_ c: CGContext, _ w: CGFloat, _ segs: [[CGPoint]]) {
  c.setLineWidth(w); c.setLineCap(.round); c.setLineJoin(.round)
  for s in segs { c.move(to: s[0]); s.dropFirst().forEach { c.addLine(to: $0) } }; c.strokePath()
}
func rotated(_ c: CGContext, _ deg: CGFloat, _ body: () -> Void) {
  c.saveGState(); c.translateBy(x: 9, y: 9); c.rotate(by: deg * .pi / 180); c.translateBy(x: -9, y: -9); body(); c.restoreGState()
}

let glyphs: [(String, String, Glyph)] = [
  ("A", "Eyedropper", { c in rotated(c, 45) {
    c.addPath(CGPath(roundedRect: CGRect(x: 7.1, y: 2.6, width: 3.8, height: 4.6), cornerWidth: 1.9, cornerHeight: 1.9, transform: nil)); c.fillPath()
    lines(c, 1.5, [[P(6.2, 7.9), P(11.8, 7.9)]])
    c.move(to: P(8.0, 8.6)); c.addLine(to: P(10.0, 8.6)); c.addLine(to: P(10.0, 12.8)); c.addLine(to: P(9, 15.4)); c.addLine(to: P(8.0, 12.8)); c.closePath(); c.fillPath() } }),
  ("B", "Drop of colour", { c in
    c.move(to: P(9, 3)); c.addCurve(to: P(13.1, 11), control1: P(10.6, 5.6), control2: P(13.1, 8))
    c.addArc(center: P(9, 11), radius: 4.1, startAngle: 0, endAngle: .pi, clockwise: false)
    c.addCurve(to: P(9, 3), control1: P(4.9, 8), control2: P(7.4, 5.6)); c.fillPath() }),
  ("C", "Paint palette", { c in
    c.fillEllipse(in: CGRect(x: 3.4, y: 3.8, width: 11.2, height: 10.4))
    c.setBlendMode(.normal)
    for (x, y) in [(6.4, 7.0), (9.6, 5.9), (12.2, 8.0), (6.0, 10.4)] as [(CGFloat, CGFloat)] { c.fillEllipse(in: CGRect(x: x - 1.05, y: y - 1.05, width: 2.1, height: 2.1)) }
    c.fillEllipse(in: CGRect(x: 9.6, y: 10.2, width: 3.6, height: 3.6))   // thumb hole
    c.setBlendMode(.clear) }),
  ("D", "Colour wheel", { c in
    c.setLineWidth(2.8); c.setLineCap(.butt)
    for k in 0..<3 { let a = CGFloat(k) * 2 * .pi / 3 - .pi / 2 + 0.18
      c.addArc(center: P(9, 9), radius: 4.4, startAngle: a, endAngle: a + 2 * .pi / 3 - 0.36, clockwise: false); c.strokePath() } }),
  ("E", "Pixel loupe", { c in
    c.setLineWidth(1.6); c.strokeEllipse(in: CGRect(x: 4.6, y: 4.6, width: 8.8, height: 8.8))
    lines(c, 1.4, [[P(9, 2.6), P(9, 5.2)], [P(9, 12.8), P(9, 15.4)], [P(2.6, 9), P(5.2, 9)], [P(12.8, 9), P(15.4, 9)]])
    c.fill(CGRect(x: 8, y: 8, width: 2, height: 2)) }),
  ("F", "Swatch fan", { c in
    for deg in [-28, 0, 28] as [CGFloat] {
      c.saveGState(); c.translateBy(x: 9, y: 14); c.rotate(by: deg * .pi / 180); c.translateBy(x: -9, y: -14)
      c.setLineWidth(1.2); c.addPath(CGPath(roundedRect: CGRect(x: 7.2, y: 3.4, width: 3.6, height: 11.2), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)); c.strokePath()
      c.restoreGState() } }),
  ("G", "RGB circles", { c in
    c.setLineWidth(1.3)
    for (x, y) in [(9, 6.9), (6.9, 10.7), (11.1, 10.7)] as [(CGFloat, CGFloat)] { c.strokeEllipse(in: CGRect(x: x - 3.3, y: y - 3.3, width: 6.6, height: 6.6)) } }),
  ("H", "Hex #", { c in lines(c, 1.7, [[P(7.6, 4), P(6.4, 14)], [P(11.6, 4), P(10.4, 14)], [P(4.6, 7.2), P(13.8, 7.2)], [P(4.2, 10.8), P(13.4, 10.8)]]) }),
]

func icon(_ px: Int, _ g: Glyph) -> CGImage {
  let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.scaleBy(x: CGFloat(px) / 18, y: CGFloat(px) / 18); c.translateBy(x: 0, y: 18); c.scaleBy(x: 1, y: -1)
  c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))
  c.addPath(RoundedRectangle(cornerRadius: 16 * 8.5 / 28, style: .continuous).path(in: CGRect(x: 1, y: 1, width: 16, height: 16)).cgPath); c.fillPath()
  c.setBlendMode(.clear); g(c); return c.makeImage()!
}

let args = CommandLine.arguments
if args.count > 2 {   // export one: swift drafts.swift export LETTER folder
  let g = glyphs.first { $0.0 == args[2] }!
  for (n, s) in [("MenuBarIcon.png", 1), ("MenuBarIcon@2x.png", 2), ("MenuBarIcon@3x.png", 3)] {
    try! NSBitmapImageRep(cgImage: icon(18 * s, g.2)).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3] + "/" + n)) }
  exit(0)
}
let cols = 4, cellW = 230, cellH = 200
let W = cols * cellW, H = cellH * ((glyphs.count + cols - 1) / cols)
let p = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
p.setFillColor(.white); p.fill(CGRect(x: 0, y: 0, width: W, height: H))
NSGraphicsContext.current = NSGraphicsContext(cgContext: p, flipped: false)
func tint(_ img: CGImage, _ r: CGRect, white: Bool) { p.saveGState(); p.interpolationQuality = .none; p.clip(to: r, mask: img); p.setFillColor(CGColor(gray: white ? 1 : 0, alpha: 1)); p.fill(r); p.restoreGState() }
for (i, g) in glyphs.enumerated() {
  let ox = CGFloat(i % cols * cellW), oy = CGFloat(H - (i / cols + 1) * cellH)
  p.setFillColor(CGColor(gray: 0.95, alpha: 1)); p.fill(CGRect(x: ox + 15, y: oy + 55, width: 120, height: 120))
  tint(icon(100, g.2), CGRect(x: ox + 25, y: oy + 65, width: 100, height: 100), white: false)
  for (j, dark) in [false, true].enumerated() {
    let bar = CGRect(x: ox + 145, y: oy + 130 - CGFloat(j) * 40, width: 70, height: 30)
    p.setFillColor(CGColor(gray: dark ? 0.12 : 0.9, alpha: 1)); p.fill(bar)
    tint(icon(36, g.2), CGRect(x: bar.midX - 18, y: bar.midY - 18, width: 36, height: 36), white: dark)   // 2x, real size on Retina
  }
  p.setFillColor(CGColor(gray: 0.12, alpha: 1)); p.fill(CGRect(x: ox + 145, y: oy + 55, width: 30, height: 30))
  tint(icon(18, g.2), CGRect(x: ox + 151, y: oy + 61, width: 18, height: 18), white: true)                 // 1x, like your monitor
  NSAttributedString(string: "\(g.0)  \(g.1)", attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .semibold)]).draw(at: NSPoint(x: ox + 15, y: oy + 22))
}
try! NSBitmapImageRep(cgImage: p.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
