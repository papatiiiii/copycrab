import Foundation

/// The shape of what was captured: plain paragraphs, lists and tables, in reading order.
/// This is what lets Copycrab paste a list as a list instead of one flat blob.
struct StructuredText: Equatable, Codable {
    enum Block: Equatable, Codable {
        case paragraph(lines: [String])
        case list(List)
        case table(Table)
    }

    /// A table as rows of cell texts (a merged cell's text sits in its first cell; the rest are empty).
    struct Table: Equatable, Codable {
        var rows: [[String]]
        var columnCount: Int { rows.map(\.count).max() ?? 0 }
    }

    struct List: Equatable, Codable {
        enum Kind: Equatable, Codable { case bullet, number, letter }
        var kind: Kind
        var items: [Item]
        var isOrdered: Bool { kind != .bullet }
    }

    struct Item: Equatable, Codable {
        /// The marker as it should appear when pasted, e.g. "•", "1.", "b)".
        var marker: String
        var text: String
    }

    var blocks: [Block]
    /// For each paragraph (by block index), which of its line breaks only came from wrapping.
    /// Worked out from where the lines sat on screen; missing for older captures.
    var wraps: [Int: [Bool]]? = nil
    /// Code: one paragraph of lines kept exactly, indentation included. Never joined, never tidied.
    var isCode: Bool? = nil
    /// For code: the text as an ordinary (spell-checked) reading, for the notice's "As text".
    var asProse: [String]? = nil

    var isEmpty: Bool { blocks.isEmpty }
    var hasLists: Bool {
        blocks.contains { if case .list = $0 { return true } else { return false } }
    }
    var tables: [Table] {
        blocks.compactMap { if case .table(let table) = $0 { return table } else { return nil } }
    }
    var hasTables: Bool { !tables.isEmpty }
    /// Lists and tables need the rich clipboard formats to paste as what they are.
    var needsRichText: Bool { hasLists || hasTables }

    /// Tables as plain lines of words (cells separated by spaces), for "As text".
    var textWithoutTables: String {
        blocks.enumerated().map { index, block in
            switch block {
            case .table(let table): return table.rows.map { $0.filter { !$0.isEmpty }.joined(separator: " ") }.joined(separator: "\n")
            default: return StructuredText(blocks: [block], wraps: wraps?[index].map { [0: $0] }).plainText(lineBreaks: .smart)
            }
        }
        .joined(separator: "\n")
    }

    // MARK: Output

    /// Text for apps that only take plain text: "• item" and "1. item", one per line.
    func plainText(lineBreaks: LineBreaks) -> String {
        if isCode == true, lineBreaks != .join, case .paragraph(let lines)? = blocks.first {
            return lines.joined(separator: "\n")
        }
        if lineBreaks == .join {
            // One line: paragraphs flow on, list items separated by semicolons.
            let pieces = blocks.enumerated().map { index, block -> String in
                switch block {
                case .paragraph(let lines):
                    return lines.dropFirst().reduce(lines.first ?? "") { LineJoiner.glue($0, $1) }
                case .list(let list):
                    return list.items.map(\.text).joined(separator: "; ")
                case .table(let table):
                    return table.rows.map { $0.filter { !$0.isEmpty }.joined(separator: " ") }.joined(separator: "; ")
                }
            }
            return pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return blocks.enumerated().map { index, block in
            switch block {
            case .paragraph(let lines):
                return paragraphLines(index, lines, lineBreaks).joined(separator: "\n")
            case .list(let list):
                return list.items.map { "\($0.marker) \($0.text)" }.joined(separator: "\n")
            case .table(let table):
                // Tabs between cells, a line per row: spreadsheets put each value in its own cell.
                return table.rows.map { $0.joined(separator: "\t") }.joined(separator: "\n")
            }
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A paragraph's lines after joining the ones that only wrapped (in smart mode).
    private func paragraphLines(_ index: Int, _ lines: [String], _ lineBreaks: LineBreaks) -> [String] {
        guard lineBreaks == .smart else { return lines }
        return LineJoiner.join(lines, wraps: wraps?[index] ?? LineJoiner.wraps(text: lines))
    }

    /// Whether the text has more than one line in this mode.
    func hasLineBreaks(_ lineBreaks: LineBreaks) -> Bool { plainText(lineBreaks: lineBreaks).contains("\n") }

    /// Rich version, so Notes, Pages, Mail, Google Docs and Word paste a real list.
    func html(lineBreaks: LineBreaks) -> String {
        if isCode == true, lineBreaks != .join {
            let head = Self.element("head", Self.open("meta", attributes: " charset=\"utf-8\""))
            return Self.element("html", head + Self.element("body", Self.element("pre", Self.escape(plainText(lineBreaks: .keep)))))
        }
        let body = blocks.enumerated().map { index, block -> String in
            switch block {
            case .paragraph(let lines):
                let separator = lineBreaks == .join ? " " : Self.open("br")
                return Self.element("p", paragraphLines(index, lines, lineBreaks).map(Self.escape).joined(separator: separator))
            case .list(let list):
                let items = list.items.map { Self.element("li", Self.escape($0.text)) }.joined()
                switch list.kind {
                case .bullet:
                    return Self.element("ul", items)
                case .number:
                    let start = list.items.first.flatMap { Int($0.marker.filter(\.isNumber)) } ?? 1
                    return Self.element("ol", items, attributes: start == 1 ? "" : " start=\"\(start)\"")
                case .letter:
                    let first = list.items.first?.marker.first { $0.isLetter }
                    let type = (first?.isUppercase ?? false) ? "A" : "a"
                    return Self.element("ol", items, attributes: " type=\"\(type)\"")
                }
            case .table(let table):
                let rows = table.rows.map { row in
                    Self.element("tr", row.map { Self.element("td", Self.escape($0)) }.joined())
                }.joined()
                return Self.element("table", Self.element("tbody", rows))
            }
        }
        .joined(separator: "\n")
        // A complete little page: web-based apps (Notion, Google Docs) are pickier about fragments.
        let head = Self.element("head", Self.open("meta", attributes: " charset=\"utf-8\""))
        return Self.element("html", head + Self.element("body", body))
    }

    // Markup is built from character codes: lt = U+003C, gt = U+003E, amp = U+0026.
    private static let lt = "\u{3C}", gt = "\u{3E}", amp = "\u{26}"

    private static func open(_ name: String, attributes: String = "") -> String {
        lt + name + attributes + gt
    }

    private static func element(_ name: String, _ content: String, attributes: String = "") -> String {
        open(name, attributes: attributes) + content + lt + "/" + name + gt
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: amp, with: amp + "amp;")
            .replacingOccurrences(of: lt, with: amp + "lt;")
            .replacingOccurrences(of: gt, with: amp + "gt;")
    }
}
