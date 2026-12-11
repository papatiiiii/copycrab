// Turns PNG frames (f0000.png …) into a looping GIF with one shared, well-chosen palette and a light
// ordered dither, so soft shadows stay smooth instead of banding.
// Frames come from the app: Copycrab --render-film DIR 30 --no-hello
// usage: frames2gif dir out.gif first last step fps
// The README GIF: frames2gif DIR screenshots/demo.gif 0 611 1 30
import Foundation; import ImageIO; import CoreGraphics; import UniformTypeIdentifiers

let a = CommandLine.arguments
let dir = a[1], out = a[2]
let first = Int(a[3])!, last = Int(a[4])!, step = Int(a[5])!, fps = Double(a[6])!
let idx = Array(stride(from: first, through: last, by: step))
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func load(_ i: Int) -> (w: Int, h: Int, px: [UInt8]) {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: String(format: "%@/f%04d.png", dir, i)) as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let w = img.width, h = img.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, px)
}

// 1. Palette: median cut over pixels sampled from frames across the clip.
var samples: [(Int, Int, Int)] = []
for i in stride(from: first, through: last, by: max(1, (last - first) / 40)) {
    let f = load(i)
    var p = 0
    while p < f.px.count { samples.append((Int(f.px[p]), Int(f.px[p + 1]), Int(f.px[p + 2]))); p += 4 * 7 }
}
var boxes = [samples]
while boxes.count < 255 {
    // Split the box with the widest spread (weighted by size, so big flat areas still get shades).
    var best = -1, bestScore = -1.0, bestAxis = 0
    for (n, b) in boxes.enumerated() where b.count > 1 {
        var lo = [255, 255, 255], hi = [0, 0, 0]
        for c in b { for k in 0..<3 { let v = k == 0 ? c.0 : k == 1 ? c.1 : c.2; lo[k] = min(lo[k], v); hi[k] = max(hi[k], v) } }
        let spans = (0..<3).map { hi[$0] - lo[$0] }
        let axis = spans.firstIndex(of: spans.max()!)!
        let score = Double(spans[axis]) * pow(Double(b.count), 0.35)
        if score > bestScore { bestScore = score; best = n; bestAxis = axis }
    }
    if best < 0 || bestScore <= 0 { break }
    let sorted = boxes[best].sorted { bestAxis == 0 ? $0.0 < $1.0 : bestAxis == 1 ? $0.1 < $1.1 : $0.2 < $1.2 }
    let mid = sorted.count / 2
    boxes[best] = Array(sorted[..<mid]); boxes.append(Array(sorted[mid...]))
}
var palette: [(Int, Int, Int)] = boxes.map { b in
    let n = b.count
    return (b.reduce(0) { $0 + $1.0 } / n, b.reduce(0) { $0 + $1.1 } / n, b.reduce(0) { $0 + $1.2 } / n)
}
palette.append((255, 255, 255))   // pure white stays pure white

// 2. Map with a 4×4 ordered dither (stable from frame to frame, so nothing shimmers).
let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { ($0 + 0.5) / 16 - 0.5 }
let amp = 5.0
var cache = [Int32](repeating: -1, count: 1 << 18)
func nearest(_ r: Int, _ g: Int, _ b: Int) -> Int {
    let key = (r >> 2) << 12 | (g >> 2) << 6 | (b >> 2)
    if cache[key] >= 0 { return Int(cache[key]) }
    var best = 0, bd = Int.max
    for (n, c) in palette.enumerated() {
        let dr = c.0 - r, dg = c.1 - g, db = c.2 - b
        let d = 3 * dr * dr + 4 * dg * dg + 2 * db * db
        if d < bd { bd = d; best = n }
    }
    cache[key] = Int32(best); return best
}

let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.gif.identifier as CFString, idx.count, nil)!
CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps, kCGImagePropertyGIFUnclampedDelayTime: 1 / fps]] as CFDictionary
var table = [UInt8](); for c in palette { table += [UInt8(c.0), UInt8(c.1), UInt8(c.2)] }
let indexed = CGColorSpace(indexedBaseSpace: cs, last: palette.count - 1, colorTable: table)!
for i in idx {
    let f = load(i)
    var out = [UInt8](repeating: 0, count: f.w * f.h)
    for y in 0..<f.h {
        for x in 0..<f.w {
            let p = (y * f.w + x) * 4
            let d = Int(bayer[(y & 3) * 4 + (x & 3)] * amp * 2)
            let r = min(255, max(0, Int(f.px[p]) + d)), g = min(255, max(0, Int(f.px[p + 1]) + d)), b = min(255, max(0, Int(f.px[p + 2]) + d))
            out[y * f.w + x] = UInt8(nearest(r, g, b))
        }
    }
    let provider = CGDataProvider(data: Data(out) as CFData)!
    let img = CGImage(width: f.w, height: f.h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: f.w, space: indexed,
                      bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    CGImageDestinationAddImage(dest, img, props)
}
CGImageDestinationFinalize(dest)
print(idx.count, "frames,", palette.count, "colours,", ((try? FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0) / 1024, "KB")
