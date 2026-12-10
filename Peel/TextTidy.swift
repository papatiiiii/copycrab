import Foundation

/// A quiet clean-up of what the reader saw: only fixes that are almost never what the text meant.
/// Stray spaces, look-alike letters inside numbers, ligatures, invisible characters, a misread opening quote.
/// (Words split by a hyphen at a line wrap are put back together by LineJoiner.) Never used on code.
enum TextTidy {
    static func tidy(_ text: String) -> String {
        var s = text
        // Ligatures and odd spaces that sneak in from PDFs and web pages.
        for (from, to) in [("ﬁ", "fi"), ("ﬂ", "fl"), ("ﬀ", "ff"), ("ﬃ", "ffi"), ("ﬄ", "ffl"), ("ﬅ", "ft"), ("ﬆ", "st"),
                           ("\u{00A0}", " "), ("\u{202F}", " "), ("\u{2009}", " ")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        s.removeAll { "\u{200B}\u{200C}\u{200D}\u{FEFF}".contains($0) }
        // Stray spaces: doubled ones, before a comma, full stop or closing bracket, after an opening bracket.
        s = replace(s, #"(?<=\S) {2,}"#, " ")
        s = replace(s, #"(?<=[\p{L}\p{N}\)\]"”’]) +(?=[,.](?:\s|$))"#, "")
        s = replace(s, #"(?<=\S) +(?=[\)\]\}])"#, "")
        s = replace(s, #"(?<=[\(\[\{]) +(?=\S)"#, "")
        // An opening quote read as an asterisk: (*Q4 pipeline review”) → (“Q4 pipeline review”). Right after an
        // opening bracket it always is; elsewhere only when a closing quote follows. Straight or curly to match the text.
        let open = s.contains("”") || !s.contains("\"") ? "“" : "\""
        s = replace(s, #"(?<=[\(\[])\*(?=[\p{L}\p{N}])(?![^*\n]*\*)"#, open)
        s = replace(s, #"(?<=^|\s)\*(?=[\p{L}\p{N}][^*“”"\n]*[”"])"#, open)
        // A full stop read as a bullet at the end of a sentence: "after lunch •" → "after lunch."
        s = replace(s, #"(?<=[\p{L}\p{N}\)]) ?[•·]$"#, ".")
        // Look-alike letters inside a number: "1O0" → "100", "2l5" → "215". Only when the word is mostly digits.
        s = fixNumbers(s)
        return s
    }

    static func tidy(_ result: StructuredText) -> StructuredText {
        guard result.isCode != true else { return result }
        var out = result
        out.blocks = result.blocks.map { block in
            switch block {
            case .paragraph(let lines): return .paragraph(lines: lines.map(tidy))
            case .list(var list):
                list.items = list.items.map { StructuredText.Item(marker: $0.marker, text: tidy($0.text)) }
                return .list(list)
            case .table(var table):
                table.rows = table.rows.map { $0.map(tidy) }
                return .table(table)
            }
        }
        return out
    }

    private static func replace(_ s: String, _ pattern: String, _ with: String) -> String {
        s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }

    private static let numberish = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])[0-9OolI][0-9OolI.,]*[0-9OolI](?![\p{L}\p{N}])"#)

    private static func fixNumbers(_ s: String) -> String {
        let ns = s as NSString
        var out = s
        for match in numberish.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let word = ns.substring(with: match.range)
            let digits = word.filter(\.isNumber).count, letters = word.filter(\.isLetter).count
            guard letters > 0, digits >= 2, digits > letters else { continue }
            let fixed = String(word.map { c -> Character in
                switch c { case "O", "o": return "0"; case "l", "I": return "1"; default: return c }
            })
            out = (out as NSString).replacingCharacters(in: match.range, with: fixed)
        }
        return out
    }
}
