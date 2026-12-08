import AppKit
// usage: render input.html output.png
let args = CommandLine.arguments
let source = try! String(contentsOfFile: args[1], encoding: .utf8)
let attr: NSAttributedString
if args[1].hasSuffix(".txt") {
    // Plain lines; "MARKER<tab>TEXT" lines get a hanging indent like a real list.
    let out = NSMutableAttributedString()
    let font = NSFont(name: "Helvetica", size: 22)!
    for line in source.split(separator: "\n", omittingEmptySubsequences: false) where !line.isEmpty {
        let style = NSMutableParagraphStyle()
        if line.contains("\t") {
            style.headIndent = 36; style.firstLineHeadIndent = 0
            style.tabStops = [NSTextTab(textAlignment: .left, location: 36)]
        }
        out.append(NSAttributedString(string: line + "\n", attributes: [.font: font, .paragraphStyle: style]))
    }
    attr = out
} else {
    let styled = "<meta charset=\"utf-8\"><div style=\"font-family: Helvetica; font-size: 22px\">" + source + "</div>"
    attr = NSAttributedString(html: styled.data(using: .utf8)!, documentAttributes: nil)!
}
let width: CGFloat = 640
let bounds = attr.boundingRect(with: NSSize(width: width, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading])
let size = NSSize(width: width + 80, height: ceil(bounds.height) + 80)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width*2), pixelsHigh: Int(size.height*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
attr.draw(with: NSRect(x: 40, y: 40, width: width, height: bounds.height), options: [.usesLineFragmentOrigin, .usesFontLeading])
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
