import CoreGraphics
import Foundation

/// Finds bulleted and numbered lists in recognized lines of text.
/// Works on every macOS version, using only the text and where each line sits.
enum ListDetector {
    struct Line {
        var text: String
        /// In image pixels, origin at the bottom-left (Vision's convention).
        var box: CGRect
    }

    static func structure(from lines: [Line]) -> StructuredText {
        var blocks: [StructuredText.Block] = []
        var paragraph: [Line] = []
        var wraps: [Int: [Bool]] = [:]
        var pending: [(item: StructuredText.Item, kind: StructuredText.List.Kind, box: CGRect, rawLine: String)] = []

        func flushParagraph() {
            if !paragraph.isEmpty {
                wraps[blocks.count] = LineJoiner.wraps(paragraph)
                blocks.append(.paragraph(lines: paragraph.map(\.text)))
            }
            paragraph = []
        }

        // A run of list items only counts as a list when there are at least two,
        // so a single sentence starting with "1." or "A." stays as normal text.
        func flushList() {
            guard !pending.isEmpty else { return }
            if pending.count >= 2 {
                flushParagraph()
                blocks.append(.list(.init(kind: pending[0].kind, items: pending.map(\.item))))
            } else {
                paragraph.append(contentsOf: pending.map { Line(text: $0.rawLine, box: $0.box) })
            }
            pending = []
        }

        for (index, line) in lines.enumerated() {
            let text = line.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }

            if let marker = parseMarker(text, next: lines[safe: index + 1]?.text, previous: lines[safe: index - 1]?.text) {
                if let last = pending.last, last.kind != marker.kind { flushList() }
                if pending.isEmpty { flushParagraph() }
                pending.append((marker.item, marker.kind, line.box, text))
                continue
            }

            // A wrapped line of the previous item: indented past where the marker starts.
            if let last = pending.last, isContinuation(line.box, of: last.box) {
                pending[pending.count - 1].item.text += " " + text
                pending[pending.count - 1].rawLine += " " + text
                continue
            }

            flushList()
            paragraph.append(Line(text: text, box: line.box))
        }
        flushList()
        flushParagraph()
        return StructuredText(blocks: blocks, wraps: wraps)
    }

    // MARK: Markers

    private static let bulletCharacters = Set("•◦▪▫●○■□►▸‣⁃∙·*–—-✓✔")

    /// Vision sometimes reads a round bullet as one of these letters.
    private static let misreadBullets = Set("eo°")

    private struct Marker {
        var item: StructuredText.Item
        var kind: StructuredText.List.Kind
    }

    private static func parseMarker(_ text: String, next: String?, previous: String?) -> Marker? {
        guard let first = text.first else { return nil }

        // • item
        if bulletCharacters.contains(first) {
            let rest = text.dropFirst().trimmingCharacters(in: .whitespaces)
            // "-5°C" or "—" alone aren't list items.
            guard !rest.isEmpty, !(first == "-" && rest.first?.isNumber == true) else { return nil }
            return Marker(item: .init(marker: "•", text: rest), kind: .bullet)
        }

        // e item / o item (a misread bullet), only when a neighbouring line does the same.
        if misreadBullets.contains(first), text.dropFirst().first == " " {
            let looksLikeList = [next, previous].contains { $0?.first == first && $0?.dropFirst().first == " " }
            if looksLikeList {
                return Marker(item: .init(marker: "•", text: text.dropFirst(2).trimmingCharacters(in: .whitespaces)), kind: .bullet)
            }
        }

        // 1. item, 2) item, (3) item, 1.2 item
        if let match = text.firstMatch(of: #/^\(?(\d{1,3}(?:\.\d{1,3})*)[.)]?\)?\s+(.+)$/#) {
            let raw = String(text.prefix(upTo: match.output.2.startIndex)).trimmingCharacters(in: .whitespaces)
            // A bare number like "42 people" isn't a list marker; it needs "." or ")" or a dotted number.
            let hasPunctuation = raw.contains(".") || raw.contains(")")
            guard hasPunctuation else { return nil }
            return Marker(item: .init(marker: raw, text: String(match.output.2)), kind: .number)
        }

        // a. item, B) item, (c) item — only when a neighbour is also lettered, to skip "A. Smith".
        if let match = text.firstMatch(of: #/^\(?([a-zA-Z])[.)]\s+(.+)$/#) {
            let isLettered: (String?) -> Bool = { $0?.firstMatch(of: #/^\(?[a-zA-Z][.)]\s+/#) != nil }
            guard isLettered(next) || isLettered(previous) else { return nil }
            let raw = String(text.prefix(upTo: match.output.2.startIndex)).trimmingCharacters(in: .whitespaces)
            return Marker(item: .init(marker: raw, text: String(match.output.2)), kind: .letter)
        }

        return nil
    }

    private static func isContinuation(_ box: CGRect, of itemBox: CGRect) -> Bool {
        let lineHeight = max(itemBox.height, 1)
        let indent = box.minX - itemBox.minX
        let gap = itemBox.minY - box.maxY
        return indent > lineHeight * 0.6 && gap < lineHeight * 1.2
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
