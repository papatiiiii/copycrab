import Vision

/// Reads text in an image with Apple's on-device Vision framework.
/// Nothing leaves the Mac.
enum TextRecognizer {
    static func recognize(_ image: CGImage, keepLineBreaks: Bool) async throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        try VNImageRequestHandler(cgImage: image).perform([request])

        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines
            .joined(separator: keepLineBreaks ? "\n" : " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
