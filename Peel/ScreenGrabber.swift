import Foundation
import ImageIO

/// Takes a picture of part of the screen with macOS's own screenshot tool
/// (the same crosshair as ⇧⌘4). Because the person picks the area themselves,
/// macOS doesn't ask for Screen Recording permission.
enum ScreenGrabber {
    enum GrabError: Error { case unreadableImage }

    /// Shows the crosshair and waits. Returns nil when the person presses Escape.
    static func captureInteractively() async throws -> CGImage? {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("snipsnip-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }

        // -i: interactive selection, -x: no shutter sound.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-x", file.path]
            process.terminationHandler = { _ in continuation.resume() }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }

        // Escape leaves no file behind: that's a cancel, not an error.
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw GrabError.unreadableImage }
        return image
    }
}
