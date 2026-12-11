import Foundation
import CoreGraphics

/// Code is text where every space and symbol matters. When a pinch looks like code, it's read again without
/// spell-check (so names and symbols stay as written) and each line gets back its indentation, worked out from
/// how far from the left it starts. Lines are never joined and nothing is tidied.
enum CodeReader {
    /// Whether these lines look like code: most of them have code's shape (ending in { } ; or a call,
    /// an assignment, a keyword followed by code). Prose with the odd bracket doesn't pass.
    static func looksLikeCode(_ lines: [ListDetector.Line]) -> Bool {
        let texts = rows(lines).map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard texts.count >= 2 else { return false }
        let codey = texts.filter(isCodeLine).count
        let strong = texts.contains { $0.contains(where: { "{};=".contains($0) }) || $0.range(of: #"\w\("#, options: .regularExpression) != nil }
        return strong && Double(codey) >= Double(texts.count) * 0.6
    }

    private static let keyword = #"^(func|let|var|const|def|class|struct|enum|return|import|from|if|elif|else|for|while|switch|case|guard|function|public|private|static|async|await|try|catch|print|console\.|#include|package|fn|use|SELECT|UPDATE|INSERT)\b"#

    static func isCodeLine(_ line: String) -> Bool {
        if line.count <= 2, line.allSatisfy({ "{}()[];".contains($0) }) { return true }          // "}" or "});"
        if let last = line.last, "{};".contains(last) { return true }
        if line.hasPrefix("//") || line.hasPrefix("# ") && line.count < 60 || line.hasPrefix("<") && line.hasSuffix(">") { return true }
        if line.range(of: #"\w\([^)]*\)?:?$"#, options: .regularExpression) != nil, !line.contains(". ") { return true }   // call(…) / def f(x):
        if line.range(of: #"^[a-z_$][\w.\[\]]*\s?(=|\+=|-=|:=|==)\s?\S"#, options: .regularExpression) != nil { return true }  // x = 1
        if line.range(of: #"^(SELECT|FROM|WHERE|JOIN|LEFT JOIN|GROUP BY|ORDER BY|INSERT INTO|UPDATE|SET|VALUES|LIMIT)\b"#, options: .regularExpression) != nil { return true }
        if line.range(of: keyword, options: .regularExpression) != nil,
           line.contains(where: { "(){}=:;<>[]".contains($0) }) { return true }
        if line.contains("=>") || line.contains("->") || line.contains("&&") || line.contains("||") { return true }
        return false
    }

    /// The lines as code: in order top to bottom, each indented as on screen, blank lines where there was a gap.
    /// The reader sometimes splits one line of code into pieces where there's a wide gap ("result" "= 0"):
    /// pieces on the same row are put back together, left to right.
    static func rows(_ lines: [ListDetector.Line]) -> [ListDetector.Line] {
        var rows: [ListDetector.Line] = []
        for line in lines.filter({ !$0.text.isEmpty }).sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = rows.last, abs(last.box.midY - line.box.midY) < min(last.box.height, line.box.height) * 0.5 {
                let (a, b) = last.box.minX <= line.box.minX ? (last, line) : (line, last)
                rows[rows.count - 1] = ListDetector.Line(text: a.text + " " + b.text, box: a.box.union(b.box))
            } else {
                rows.append(line)
            }
        }
        return rows
    }

    static func lines(_ lines: [ListDetector.Line]) -> [String] {
        let sorted = rows(lines)
        guard let left = sorted.map(\.box.minX).min() else { return [] }
        // How wide one character is, from the text itself (a median, so one odd line doesn't skew it).
        let widths = sorted.map { $0.box.width / CGFloat(max($0.text.count, 1)) }.sorted()
        let charWidth = max(widths[widths.count / 2], 1)
        let offsets = sorted.map { ($0.box.minX - left) / charWidth }
        // The indent step (2 or 4 spaces). In a monospaced font (every line's characters the same width) the
        // smallest indent can be counted in characters; in a proportional one a space is narrower than an
        // average letter, so counting is unreliable and 4 is the safer guess.
        let smallest = offsets.filter { $0 >= 0.7 }.min()
        // (Short lines like "}" are left out: the reader's box adds a little padding that skews them.)
        let long = sorted.filter { $0.text.count >= 8 }.map { $0.box.width / CGFloat($0.text.count) }.sorted()
        let spread = long.count >= 3 ? (long[long.count - 1] - long[0]) / charWidth : 1
        let monospaced = spread < 0.12
        let step = monospaced && (smallest ?? 4) < 3 ? 2 : 4
        // Indent levels: the distinct starting positions, left to right (positions within about a character
        // count as the same). Ranking them is steadier than dividing, which drifts on deep indents.
        var stops: [CGFloat] = []
        for offset in offsets.sorted() where stops.last.map({ offset - $0 > 0.8 }) ?? true { stops.append(offset) }
        let heights = sorted.map(\.box.height).sorted()
        let lineHeight = heights[heights.count / 2]

        var out: [String] = []
        for (index, line) in sorted.enumerated() {
            // A gap between lines of about a line or more: there was an empty line.
            if index > 0, sorted[index - 1].box.minY - line.box.maxY > lineHeight * 0.9 { out.append("") }
            let level = stops.lastIndex { $0 <= offsets[index] + 0.4 } ?? 0
            out.append(String(repeating: " ", count: level * step) + line.text)
        }
        return out
    }

    /// A guess at the language, for the notice. Nil when unsure.
    static func language(_ lines: [String]) -> String? {
        let text = lines.joined(separator: "\n")
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        if has(#"(?m)^\s*(def |elif |import \w+$|from \w+ import)"#) || has(#"(?m):\s*$"#) && !has(#"[{};]\s*$"#) { return "Python" }
        if has(#"\bfunction\s*\w*\(|console\.|=> |\bconst \w+ = |;\s*$"#) && !has(#"\bfunc |\bguard "#) { return "JavaScript" }
        if has(#"\bfunc |\bguard |\blet \w+(: \w+)? = |\bvar \w+: "#) { return "Swift" }
        if has(#"(?i)^\s*(SELECT|UPDATE|INSERT|CREATE)\b"#) { return "SQL" }
        if has(#"<(div|span|html|body|p|a)\b"#) { return "HTML" }
        if has(#"(?m)^\s*[.#]?[\w-]+\s*\{\s*$"#) && has(#"(?m)^\s*[\w-]+:\s*[^;]+;\s*$"#) { return "CSS" }
        if has(#"\bfn \w+\(|\blet mut "#) { return "Rust" }
        if has(#"#include|std::"#) { return "C++" }
        return nil
    }
}
