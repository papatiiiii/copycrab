import AppKit

/// Runs one capture: macOS's crosshair lets the person drag a box,
/// then the text inside it is read and put on the clipboard.
@MainActor
final class CaptureCoordinator {
    static let shared = CaptureCoordinator()

    private var isCapturing = false

    func start() {
        guard !isCapturing else { return }
        isCapturing = true

        Task {
            defer { isCapturing = false }
            do {
                guard let image = try await ScreenGrabber.captureInteractively() else { return }   // Escape
                let result = try await TextRecognizer.recognize(image, keepStructure: Prefs.keepStructure)
                guard !result.isEmpty else { Toast.show("No text found", symbol: "text.magnifyingglass"); return }
                Clipboard.write(result, keepLineBreaks: Prefs.keepLineBreaks)
                CaptureHistory.shared.add(result)
                Toast.show(result.hasLists ? "Copied as a list" : "Copied", symbol: "checkmark.circle.fill")
                if Prefs.playSound { NSSound(named: "Pop")?.play() }
            } catch {
                Toast.show("Couldn’t read the screen", symbol: "exclamationmark.triangle.fill")
            }
        }
    }
}
