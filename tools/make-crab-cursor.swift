// Preview sheet of SnipSnip's crab cursor poses (the cursor itself is drawn live by Peel/CrabArt.swift).
//
//   swiftc -o /tmp/crab tools/make-crab-cursor.swift Peel/CrabArt.swift && /tmp/crab sheet.png
import AppKit

MainActor.assumeIsolated {
    let poses: [(Bool, CrabCursor.Eyes)] = [
        (true, CrabCursor.restingEyes), (false, .look(dx: 1, dy: 0)), (true, .look(dx: 0, dy: 1)),
        (true, .blink), (false, .happy),
    ]
    let W = 150 * poses.count + 20, H = 260
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, pose) in poses.enumerated() {
        let x = 20 + i * 150
        let big = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
        big.addRepresentation(CrabArt.bitmap(clawOpen: pose.0, eyes: pose.1, scale: 7))
        big.draw(in: NSRect(x: x, y: 112, width: 128, height: 128))
        for (j, bg) in [NSColor.white, NSColor(white: 0.15, alpha: 1)].enumerated() {
            let box = NSRect(x: x + j * 66, y: 30, width: 58, height: 58)
            bg.setFill(); NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
            let small = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
            small.addRepresentation(CrabArt.bitmap(clawOpen: pose.0, eyes: pose.1, scale: 2))
            small.draw(in: NSRect(x: box.midX - 18, y: box.midY - 18, width: 36, height: 36))
        }
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
