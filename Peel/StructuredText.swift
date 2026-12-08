import Foundation

/// The shape of what was captured: plain paragraphs and lists, in reading order.
/// This is what lets Peel paste a list as a list instead of one flat blob.
struct StructuredText: Equatable, Codable {
    enum Block: Equatable, Codable {
        case paragraph(lines: [String])
        case list(List)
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

    var isEmpty: Bool { blocks.isEmpty }
    var hasLists: Bool {
        blocks.contains { if case .list = $0 { return true } else { return false } }
    }

    // MARK: Output

    /// Text for apps that only take plain text: "• item" and "1. item", one per line.
    func plainText(keepLineBreaks: Bool) -> String {
        blocks.map { block in
            switch block {
            case .paragraph(let lines):
                return lines.joined(separator: keepLineBreaks ? "\n" : " ")
            case .list(let list):
                return list.items.map { "\($0.marker) \($0.text)" }.joined(separator: "\n")
            }
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rich version, so Notes, Pages, Mail, Google Docs and Word paste a real list.
    func html(keepLineBreaks: Bool) -> String {
        let body = blocks.map { block -> String in
            switch block {
            case .paragraph(let lines):
                let separator = keepLineBreaks ? Self.open("br") : " "
                return Self.element("p", lines.map(Self.escape).joined(separator: separator))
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
            }
        }
        .joined(separator: "\n")
        return Self.open("meta", attributes: " charset=\"utf-8\"") + "\n" + body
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
