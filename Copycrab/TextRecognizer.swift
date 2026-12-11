import Vision
import AppKit

/// Reads text in an image with Apple's on-device Vision framework.
/// Nothing leaves the Mac.
enum TextRecognizer {
    static func recognize(_ image: CGImage, keepStructure: Bool) async throws -> StructuredText {
        let result = try await read(image, keepStructure: keepStructure)
        return Prefs.tidyUp ? TextTidy.tidy(result) : result
    }

    private static func read(_ image: CGImage, keepStructure: Bool) async throws -> StructuredText {
        // Plain line reading runs off the main thread, at the same time as the document reader below.
        let reading = Task.detached(priority: .userInitiated) { try recognizeLines(image) }

        // On macOS 26 and later, Apple's document reader can spot lists itself, even when the bullet
        // glyph is hard to read. It's the slow one (0.2 s to almost 1 s for a big box).
        var documentReading: Task<StructuredText?, Never>?
        if keepStructure, #available(macOS 26.0, *) {
            documentReading = Task { try? await DocumentReader.structure(of: image) }
        }

        var started = Date.now
        let lines = try await reading.value
        Timing.note("line reader", since: started)
        // Code: read again without spell-check, and keep its indentation.
        if CodeReader.looksLikeCode(lines) {
            documentReading?.cancel()
            started = Date.now
            let exact = (try? await Task.detached(priority: .userInitiated) { try recognizeLines(image, correction: false) }.value) ?? lines
            Timing.note("code re-read", since: started)
            let prose = ListDetector.structure(from: lines).plainText(lineBreaks: .smart).components(separatedBy: "\n")
            return StructuredText(blocks: [.paragraph(lines: CodeReader.lines(exact.isEmpty ? lines : exact))], isCode: true, asProse: prose)
        }
        guard keepStructure else {
            return StructuredText(blocks: lines.isEmpty ? [] : [.paragraph(lines: lines.map(\.text))],
                                  wraps: lines.isEmpty ? nil : [0: LineJoiner.wraps(lines)])
        }
        // Words with a wide gap between them ("The   meeting") can come back as separate pieces of one line.
        let fromLines = ListDetector.structure(from: joinRowPieces(lines))

        // One line, or one paragraph that only wrapped, can't be a list: no need to wait for the document reader.
        let plainProse = !fromLines.hasLists && (lines.count <= 1 || LineJoiner.wraps(lines).allSatisfy { $0 })
        if let documentReading, !plainProse {
            started = Date.now
            if let structured = await documentReading.value, structured.hasLists || structured.hasTables {
                Timing.note("document reader (extra wait)", since: started)
                return structured
            }
            Timing.note("document reader (extra wait)", since: started)
        } else {
            documentReading?.cancel()
        }
        return fromLines
    }

    /// Reads a tiny made-up picture once, quietly, soon after launch. The first read after a launch loads
    /// Vision's models, and the very first read for a new install (or a new sandbox) also has macOS build
    /// them for this Mac, which can take several seconds. Doing it here means the first real pinch is quick.
    static func warmUp() {
        let started = Date.now
        Task.detached(priority: .utility) {
            guard let image = sampleImage() else { return }
            _ = try? recognizeLines(image)
            if #available(macOS 26.0, *) { _ = try? await DocumentReader.structure(of: image) }
            Timing.note("models warmed up", since: started)
        }
    }

    private static func sampleImage() -> CGImage? {
        let size = CGSize(width: 320, height: 64)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let text = NSAttributedString(string: "Crabs walk sideways", attributes: [.font: NSFont.systemFont(ofSize: 28)])
        let line = CTLineCreateWithAttributedString(text)
        context.textPosition = CGPoint(x: 12, y: 20)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    /// For --bench: the document reader on its own (nil before macOS 26).
    static func documentReaderAlone(_ image: CGImage) async -> StructuredText? {
        guard #available(macOS 26.0, *) else { return nil }
        return try? await DocumentReader.structure(of: image)
    }

    /// Pieces of text on the same row with only a small gap between them (under about two letters' height):
    /// one line, not several. Columns further apart stay separate.
    static func joinRowPieces(_ lines: [ListDetector.Line]) -> [ListDetector.Line] {
        var out: [ListDetector.Line] = []
        for line in lines {
            if let index = out.lastIndex(where: { abs($0.box.midY - line.box.midY) < min($0.box.height, line.box.height) * 0.5 }) {
                let a = out[index].box.minX <= line.box.minX ? out[index] : line
                let b = a.box == line.box ? out[index] : line
                let gap = b.box.minX - a.box.maxX
                if gap < min(a.box.height, b.box.height) * 2, gap > -a.box.height {
                    out[index] = ListDetector.Line(text: a.text + " " + b.text, box: a.box.union(b.box))
                    continue
                }
            }
            out.append(line)
        }
        return out
    }

    nonisolated static func recognizeLines(_ image: CGImage, correction: Bool = true) throws -> [ListDetector.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = correction
        request.automaticallyDetectsLanguage = true

        try VNImageRequestHandler(cgImage: image).perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            // Vision's box is 0...1 on each axis; scale to pixels so widths and heights compare fairly.
            let box = VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height)
            return ListDetector.Line(text: text, box: box)
        }
    }
}

@available(macOS 26.0, *)
private enum DocumentReader {
    static func structure(of image: CGImage) async throws -> StructuredText {
        let observations = try await RecognizeDocumentsRequest().perform(on: image)
        guard let document = observations.first?.document, !document.lists.isEmpty || !document.tables.isEmpty else {
            return StructuredText(blocks: [])
        }

        // Paragraphs inside a list or a table are that list's or table's own text: skip them below.
        let listBoxes = document.lists.map { $0.boundingRegion.boundingBox.cgRect }
            + document.tables.map { $0.boundingRegion.boundingBox.cgRect }

        // Paragraphs, lists and tables, each with how far down the page it starts.
        var placed: [(top: CGFloat, block: StructuredText.Block)] = []

        for paragraph in document.paragraphs {
            let box = paragraph.boundingRegion.boundingBox.cgRect
            let center = CGPoint(x: box.midX, y: box.midY)
            // Skip paragraphs that are really the text of a list item.
            guard !listBoxes.contains(where: { $0.insetBy(dx: -0.005, dy: -0.005).contains(center) }) else { continue }
            let lines = paragraph.transcript
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !lines.isEmpty { placed.append((box.maxY, .paragraph(lines: lines))) }
        }

        for table in document.tables {
            let cells = table.rows.flatMap { $0 }
            let rowCount = (cells.map(\.rowRange.upperBound).max() ?? -1) + 1
            let columnCount = (cells.map(\.columnRange.upperBound).max() ?? -1) + 1
            guard rowCount > 0, columnCount > 0 else { continue }
            var grid = Array(repeating: Array(repeating: "", count: columnCount), count: rowCount)
            for cell in cells {
                let text = cell.content.text.transcript
                    .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.joined(separator: " ")
                grid[cell.rowRange.lowerBound][cell.columnRange.lowerBound] = text
            }
            grid = TableCleanup.reattachCurrency(grid)
            // Drop rows and columns that came out completely empty.
            grid.removeAll { $0.allSatisfy(\.isEmpty) }
            let usedColumns = (0..<columnCount).filter { column in grid.contains { !$0[column].isEmpty } }
            grid = grid.map { row in usedColumns.map { row[$0] } }
            guard !grid.isEmpty, !usedColumns.isEmpty else { continue }
            let box = table.boundingRegion.boundingBox.cgRect
            placed.append((box.maxY, .table(.init(rows: grid))))
        }

        for list in document.lists {
            let box = list.boundingRegion.boundingBox.cgRect
            let kind = kind(of: list.items.first?.markerType)
            let items = list.items.enumerated().map { index, item in
                StructuredText.Item(
                    marker: marker(for: item.markerString, kind: kind, index: index),
                    text: item.itemString.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                )
            }
            if !items.isEmpty { placed.append((box.maxY, .list(.init(kind: kind, items: items)))) }
        }

        // Top of the page first (Vision measures from the bottom).
        return StructuredText(blocks: placed.sorted { $0.top > $1.top }.map(\.block))
    }

    private static func kind(of marker: DocumentObservation.Container.List.Marker?) -> StructuredText.List.Kind {
        switch marker {
        case .decimal, .compositeDecimal, .decorativeDecimal: return .number
        case .lowercaseLatin, .uppercaseLatin: return .letter
        default: return .bullet
        }
    }

    private static func marker(for raw: String, kind: StructuredText.List.Kind, index: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .bullet:
            return "•"
        case .number, .letter:
            // Keep the original numbering; if it couldn't be read, count from 1.
            return trimmed.isEmpty ? "\(index + 1)." : trimmed
        }
    }
}

import os

/// Logs how long each step of a snip takes, so slow steps are easy to spot:
///   log stream --predicate 'subsystem == "app.copycrab"'
enum Timing {
    private static let log = Logger(subsystem: "app.copycrab", category: "timing")

    static func note(_ step: String, since start: Date) {
        let ms = Int(Date.now.timeIntervalSince(start) * 1000)
        log.notice("\(step, privacy: .public): \(ms) ms")
        if CommandLine.arguments.contains("--bench") || CommandLine.arguments.contains("--snip-test") { print("  \(step): \(ms) ms") }
    }
}

/// Fixes for how tables come out of the reader.
enum TableCleanup {
    private static let symbols: Set<String> = ["$", "€", "£", "¥", "₹", "CHF"]

    /// Accounting-style cells put the currency sign at the far left of the cell, and the reader often
    /// hands it to the cell before ("22 $" | "1,100.00") or gives it a column of its own ("$" | "50.00").
    /// Put the sign back on the amount it belongs to: "22" | "$1,100.00", "" | "$50.00".
    static func reattachCurrency(_ grid: [[String]]) -> [[String]] {
        var grid = grid
        for r in grid.indices {
            for c in grid[r].indices.dropLast() {
                // The amount is the next cell with something in it (empty cells can sit in between).
                guard let n = grid[r][(c + 1)...].firstIndex(where: { !$0.isEmpty }) else { continue }
                let next = grid[r][n]
                guard let first = next.first, first.isNumber || first == "-" else { continue }
                let cell = grid[r][c]
                let parts = cell.split(whereSeparator: \.isWhitespace)
                if symbols.contains(cell) {
                    grid[r][c] = ""
                    grid[r][n] = cell + next
                } else if parts.count > 1, let sign = parts.last.map(String.init), symbols.contains(sign) {
                    grid[r][c] = parts.dropLast().joined(separator: " ")
                    grid[r][n] = sign + next
                }
            }
        }
        return grid
    }
}
