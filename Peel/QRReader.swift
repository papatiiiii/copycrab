import Foundation
import Vision

/// Reads QR codes in a snip, so pinching a QR code gives you what's inside it (usually a link).
enum QRReader {
    /// The payload of the biggest QR code in the image, or nil if there is none.
    static func payload(in image: CGImage) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr, .microQR]
            try? VNImageRequestHandler(cgImage: image).perform([request])
            // The biggest code first: that's the one you drew the box around.
            let biggest = (request.results ?? []).max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
            guard let text = biggest?.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }.value
    }
}
