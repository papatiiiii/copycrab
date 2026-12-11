import CoreGraphics
import Foundation

/// What to do with the line breaks in what was read.
enum LineBreaks: String, CaseIterable {
    /// Join lines that only broke because the text wrapped; keep real breaks.
    case smart
    /// Every line as it was on screen.
    case keep
    /// Everything on one line.
    case join
}

/// Tells a line that merely wrapped (it ran to the edge and the sentence carries on)
/// from a real break (a short line, the end of a sentence before a gap, a stack of labels).
enum LineJoiner {
    /// For each gap between two lines, whether the first line just wrapped onto the next.
    /// Uses where each line sits; boxes have their origin at the bottom-left.
    static func wraps(_ lines: [ListDetector.Line]) -> [Bool] {
        guard lines.count > 1 else { return [] }
        let heights = lines.map(\.box.height).sorted()
        let lineHeight = max(heights[heights.count / 2], 1)
        let left = lines.map(\.box.minX).min()!, right = lines.map(\.box.maxX).max()!
        let width = right - left
        // Narrow stacks (an address, labels) never wrap: each line is its own thing.
        let isProse = width > lineHeight * 14
        return (0..<lines.count - 1).map { i in
            let a = lines[i], b = lines[i + 1]
            let gap = a.box.minY - b.box.maxY
            guard isProse,
                  gap < lineHeight * 0.9,                              // no paragraph gap
                  b.box.minX - left < lineHeight * 1.5                 // next line starts at the left edge
            else { return false }
            let reachesEdge = a.box.maxX >= right - width * 0.12
            let nearlyEdge = a.box.maxX >= right - width * 0.4
            return decide(a.text, b.text, reachesEdge: reachesEdge, nearlyEdge: nearlyEdge)
        }
    }

    /// The same without positions (only the text is known): judged by line lengths.
    static func wraps(text lines: [String]) -> [Bool] {
        guard lines.count > 1 else { return [] }
        let longest = lines.map(\.count).max()!
        let isProse = longest >= 30
        return (0..<lines.count - 1).map { i in
            guard isProse else { return false }
            let length = lines[i].count
            return decide(lines[i], lines[i + 1], reachesEdge: length >= longest * 8 / 10, nearlyEdge: length >= longest * 6 / 10)
        }
    }

    private static func decide(_ a: String, _ b: String, reachesEdge: Bool, nearlyEdge: Bool) -> Bool {
        let a = a.trimmingCharacters(in: .whitespaces), b = b.trimmingCharacters(in: .whitespaces)
        guard let last = a.last, let first = b.first else { return false }
        if last == ":" { return false }
        // A web address cut at the edge ("…/250498ee-bd31-") carries on onto the next line.
        if nearlyEdge, continuesAddress(a, b) { return true }
        let endsSentence = ".!?".contains(last)
        let continues = first.isLowercase
        if reachesEdge { return !endsSentence || continues }
        // A slightly shorter line can still wrap when the next one clearly carries on the sentence.
        return nearlyEdge && continues && !endsSentence
    }

    /// Lines put back together: wrapped ones joined with a space ("exam-" + "ple" becomes "example").
    static func join(_ lines: [String], wraps: [Bool]) -> [String] {
        var result: [String] = []
        for (i, line) in lines.enumerated() {
            if i > 0, wraps.indices.contains(i - 1), wraps[i - 1], let previous = result.popLast() {
                result.append(glue(previous, line))
            } else {
                result.append(line)
            }
        }
        return result
    }

    /// Two pieces of text with a space between, or none for a word split by a hyphen
    /// or a web address split across lines.
    static func glue(_ a: String, _ b: String) -> String {
        if continuesAddress(a, b) { return a + b }
        if a.hasSuffix("-"), a.dropLast().last?.isLetter == true, b.first?.isLowercase == true {
            return String(a.dropLast()) + b
        }
        return a + " " + b
    }

    /// Whether the first line ends partway through a web address and the next line carries it on:
    /// "https://jobs.example.com/250498ee-bd31-" + "46d6-9a14-0337". Emails and pages wrap long
    /// addresses at a "/" or "-", which must not turn into a space or the link breaks.
    static func continuesAddress(_ a: String, _ b: String) -> Bool {
        guard let tail = a.split(whereSeparator: \.isWhitespace).last,
              let head = b.split(whereSeparator: \.isWhitespace).first else { return false }
        var address = Substring(tail)
        while let first = address.first, "(<[\"'“‘".contains(first) { address.removeFirst() }
        let lower = address.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.") else { return false }
        // The next line starting a new address is a list of links, not one link.
        let next = head.lowercased()
        if next.hasPrefix("http") || next.hasPrefix("www.") { return false }
        // Cut right after a separator: the address clearly isn't finished. (Not after a bare "https://",
        // and not after a full stop, which more likely ends the sentence.)
        let rest = lower.drop { $0 != "/" }.drop { $0 == "/" }
        if let last = address.last, "/-_=?&#%~+".contains(last), !rest.isEmpty || lower.hasPrefix("www.") { return true }
        // The next line looks like the rest of an address: it starts with a separator or holds a path or query.
        if head.first.map({ "/-_=?&#%~+.".contains($0) }) == true { return true }
        if head.contains(where: { "/=&".contains($0) }) { return true }
        return false
    }
}
