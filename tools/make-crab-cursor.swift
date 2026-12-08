// Preview sheet of SnipSnip's crab cursor poses (the cursor itself is drawn live by Peel/CrabArt.swift).
// Also checks that no pose touches the edge of the image (it would be clipped).
//
//   cp tools/make-crab-cursor.swift /tmp/main.swift && swiftc -o /tmp/crab /tmp/main.swift Peel/CrabArt.swift Peel/CrabMood.swift Peel/StructuredText.swift && /tmp/crab sheet.png
import AppKit

MainActor.assumeIsolated {
    typealias P = CrabCursor.Pose
    let poses: [(String, P)] = [
        ("rest", P()), ("blink", P(eyes: .blink)), ("walk", P(step: 1)), ("lean L", P(step: 2, lean: -1)), ("lean R", P(step: 1, lean: 1)),
        ("wave", P(eyes: .wink, pawUp: true)), ("whoa", P(eyes: .wide, mouth: .open)), ("focus", P(eyes: .focused(dx: -1, dy: -1), mouth: .flat)),
        ("yawn", P(eyes: .blink, mouth: .open)), ("doze", P(eyes: .sleepy, mouth: .flat, extra: .zzz(1), sitting: true)), ("doze 2", P(eyes: .sleepy, mouth: .flat, extra: .zzz(2), sitting: true)),
        ("bubble 1", P(extra: .bubble(0))), ("bubble 2", P(extra: .bubble(1))), ("bubble 3", P(extra: .bubble(2))), ("snip", P(clawOpen: false, eyes: .happy)), ("got it", P(clawOpen: false, eyes: .happy, extra: .scrap)), ("got it hop", P(clawOpen: false, eyes: .happy, extra: .scrap, hop: true)),
        ("sad", P(clawOpen: false, eyes: .sad, mouth: .frown)),
        ("santa", P(outfit: .santaHat)), ("nightcap", P(eyes: .sleepy, mouth: .flat, extra: .zzz(1), sitting: true, outfit: .nightcap)),
        ("shades", P(outfit: .sunglasses)), ("santa wave", P(eyes: .wink, pawUp: true, outfit: .santaHat)),
    ]
    let cols = 5, cell = 150
    let W = cols * cell + 20, H = (poses.count + cols - 1) / cols * 230 + 20
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, (name, pose)) in poses.enumerated() {
        let x = 20 + i % cols * cell, y = H - 230 * (i / cols + 1)
        let big = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
        let bigRep = CrabArt.bitmap(pose, scale: 7)
        big.addRepresentation(bigRep)
        NSColor.white.setFill(); NSRect(x: x, y: y + 92, width: 128, height: 128).fill()
        big.draw(in: NSRect(x: x, y: y + 92, width: 128, height: 128))
        for (j, bg) in [NSColor.white, NSColor(white: 0.15, alpha: 1)].enumerated() {
            let box = NSRect(x: x + j * 66, y: y + 26, width: 58, height: 58)
            bg.setFill(); NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
            let small = NSImage(size: NSSize(width: CrabArt.sizePoints, height: CrabArt.sizePoints))
            small.addRepresentation(CrabArt.bitmap(pose, scale: 2))
            small.draw(in: NSRect(x: box.midX - 18, y: box.midY - 18, width: 36, height: 36))
        }
        (name as NSString).draw(at: NSPoint(x: x, y: y + 6), withAttributes: [.font: NSFont.systemFont(ofSize: 13)])
        // Edge check.
        let n = bigRep.pixelsWide
        var touching = 0
        for k in 0..<n { for (px, py) in [(k, 0), (k, n - 1), (0, k), (n - 1, k)] where bigRep.colorAt(x: px, y: py)!.alphaComponent > 0.02 { touching += 1 } }
        if touching > 0 { print("\(name): \(touching) edge pixels") }
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    print("ok")
}
