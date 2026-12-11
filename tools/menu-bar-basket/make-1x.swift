// Crabby artwork: © 2026 Thomas Bossee, all rights reserved. Not covered by the MIT licence (see LICENSE).
// Collect mode menu bar icon, 1x (non-Retina screens): pixel-drawn basket on the 1x crab, since a smooth drawing turns to mush at 16 px.
//   swiftc -o /tmp/mb1x tools/menu-bar-basket/make-1x.swift && /tmp/mb1x Copycrab/Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon.png OUTDIR  (then copy front.png to MenuBarBasket.png)
import AppKit
let src = NSImage(contentsOfFile: CommandLine.arguments[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
func make(_ name: String, width: Int, basket: [String], at ox: Int, _ oy: Int) {
    let c = CGContext(data: nil, width: width, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .none
    c.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
    for (r, row) in basket.enumerated() { for (col, ch) in row.enumerated() {
        let rect = CGRect(x: ox + col, y: 15 - (oy + r), width: 1, height: 1)
        switch ch {
        case "#": c.setBlendMode(.copy); c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); c.fill(rect)
        case "+": c.setBlendMode(.copy); c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.5)); c.fill(rect)
        case "-": c.setBlendMode(.clear); c.fill(rect)
        default: break
        }
    } }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2] + "/" + name + ".png"))
}
let beside = [
    " +###+ ",
    " #   # ",
    " #   # ",
    "#######",
    "-------",
    "+#####+",
    " +###+ "]
make("beside", width: 29, basket: beside, at: 22, 8)
let front = [
    "---------",
    "--+###+--",
    "--#---#--",
    "--#---#--",
    "-#######-",
    "---------",
    "-+#####+-",
    "--+###+--",
    "---------"]
make("front", width: 24, basket: front, at: 15, 7)
