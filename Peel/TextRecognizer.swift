import Vision

/// Reads text in an image with Apple's on-device Vision framework.
/// Nothing leaves the Mac.
enum TextRecognizer {
    static func recognize(_ image: CGImage, keepStructure: Bool) async throws -> StructuredText {
        // On macOS 26 and later, Apple's document reader can spot lists itself,
        // even when the bullet glyph is hard to read.
        if keepStructure, #available(macOS 26.0, *) {
            if let structured = try? await DocumentReader.structure(of: image), structured.hasLists {
                return structured
            }
        }

        let lines = try recognizeLines(image)
        if keepStructure {
            return ListDetector.structure(from: lines)
        }
        return StructuredText(blocks: lines.isEmpty ? [] : [.paragraph(lines: lines.map(\.text))])
    }

    private static func recognizeLines(_ image: CGImage) throws -> [ListDetector.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if Prefs.keepSlovenianAccents {
            // Vision has no Slovenian; Czech shares č, š and ž, so those accents survive.
            request.recognitionLanguages = ["cs-CZ", "en-US"]
            request.automaticallyDetectsLanguage = false
        } else {
            request.automaticallyDetectsLanguage = true
        }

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
        var request = RecognizeDocumentsRequest()
        if Prefs.keepSlovenianAccents {
            request.textRecognitionOptions.automaticallyDetectLanguage = false
            request.textRecognitionOptions.recognitionLanguages = [Locale.Language(identifier: "cs-CZ"), Locale.Language(identifier: "en-US")]
        }
        let observations = try await request.perform(on: image)
        guard let document = observations.first?.document, !document.lists.isEmpty else {
            return StructuredText(blocks: [])
        }

        let listBoxes = document.lists.map { $0.boundingRegion.boundingBox.cgRect }

        // Paragraphs and lists, each with how far down the page it starts.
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
