// Draws SnipSnip's menu bar icon: a squircle tile with scissors cut out (see-through),
// and writes the 1x/2x/3x template PNGs into the asset catalog.
//
//   swift tools/make-menu-bar-icon.swift [canvasPt=18] [boxPt=16]
//
// Everything is in points. The scissors keep a fixed size, centred; only the tile changes.
import AppKit
import SwiftUI

let args = CommandLine.arguments
let canvas = CGFloat(args.count > 1 ? Double(args[1])! : 18)
let box = CGFloat(args.count > 2 ? Double(args[2])! : 16)
let output = "Peel/Assets.xcassets/MenuBarIcon.imageset"

func draw(_ c: CGContext, px: CGFloat) {
    c.scaleBy(x: px / canvas, y: px / canvas)
    c.translateBy(x: 0, y: canvas); c.scaleBy(x: 1, y: -1)   // y grows downward from here
    c.setFillColor(CGColor(gray: 0, alpha: 1)); c.setStrokeColor(CGColor(gray: 0, alpha: 1))

    // The tile: Apple's continuous ("squircle") corners.
    let inset = (canvas - box) / 2
    let tile = CGRect(x: inset, y: inset, width: box, height: box)
    c.addPath(RoundedRectangle(cornerRadius: box * 8.5 / 28, style: .continuous).path(in: tile).cgPath)
    c.fillPath()

    // The scissors, cut out. Coordinates are on an 18pt grid at half-point units (36 × 36).
    c.translateBy(x: (canvas - 18) / 2, y: (canvas - 18) / 2); c.scaleBy(x: 0.5, y: 0.5)
    c.setBlendMode(.clear)
    c.setLineWidth(3.0)
    for y in [23.70, 12.30] as [CGFloat] {
        c.strokeEllipse(in: CGRect(x: 24.42 - 3.57, y: y - 3.57, width: 7.14, height: 7.14))   // finger rings
    }
    c.setLineWidth(3.2); c.setLineCap(.round)
    c.move(to: CGPoint(x: 21.57, y: 21.43)); c.addLine(to: CGPoint(x: 7.66, y: 12.30))         // blades
    c.move(to: CGPoint(x: 21.57, y: 14.57)); c.addLine(to: CGPoint(x: 7.66, y: 23.70))
    c.strokePath()
}

for (name, scale) in [("MenuBarIcon.png", 1), ("MenuBarIcon@2x.png", 2), ("MenuBarIcon@3x.png", 3)] {
    let px = Int(canvas) * scale
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, px: CGFloat(px))
    let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(output)/\(name)"))
}
print("Wrote \(Int(canvas))pt icons with a \(box)pt tile to \(output)")
