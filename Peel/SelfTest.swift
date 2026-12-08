import AppKit

/// `SnipSnip.app/Contents/MacOS/SnipSnip --read picture.png` prints what SnipSnip would copy
/// for that picture, then quits. Handy for checking list detection without the screen.
enum SelfTest {
    @MainActor
    static func read(path: String) {
        guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            print("Couldn't open \(path)")
            exit(1)
        }
        Task {
            do {
                let result = try await TextRecognizer.recognize(image, keepStructure: Prefs.keepStructure)
                for mode in LineBreaks.allCases {
                    print("--- plain text, \(mode) ---")
                    print(result.plainText(lineBreaks: mode))
                }
                print("--- html ---")
                print(result.html(lineBreaks: Prefs.lineBreaks))
                exit(0)
            } catch {
                print("Failed: \(error)")
                exit(1)
            }
        }
    }
}
