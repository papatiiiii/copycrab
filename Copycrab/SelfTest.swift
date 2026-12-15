import AppKit

/// `Copycrab.app/Contents/MacOS/Copycrab --read picture.png` prints what Copycrab would copy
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
                print("--- tables: \(result.tables.map { "\($0.columnCount) × \($0.rows.count)" }) ---")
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

    /// Times each step: the screen capture (cold and prepared ahead), then recognition the old way
    /// (document reader, then line reader) against the new way (both at once).
    @MainActor
    static func bench(path: String) async {
        guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            print("Couldn't open \(path)"); return
        }
        func ms(_ start: Date) -> Int { Int(Date.now.timeIntervalSince(start) * 1000) }
        let screen = NSScreen.main!
        let region = ScreenRegion(displayID: screen.displayID, rect: CGRect(x: 200, y: 200, width: 700, height: 300),
                                  scale: screen.backingScaleFactor)
        _ = await TextRecognizer.documentReaderAlone(image)   // warm up
        _ = try? TextRecognizer.recognizeLines(image)
        for round in 1...3 {
            print("round \(round)")
            var t = Date.now
            _ = try? await ScreenGrabber.capture(region)
            print("  capture, asking for displays after let go: \(ms(t)) ms")
            ScreenGrabber.prepare()
            try? await Task.sleep(for: .milliseconds(300))   // as if you were still dragging
            t = Date.now
            _ = try? await ScreenGrabber.capture(region)
            print("  capture, displays asked while dragging: \(ms(t)) ms")
            t = Date.now
            _ = await TextRecognizer.documentReaderAlone(image)
            let doc = ms(t)
            t = Date.now
            _ = try? TextRecognizer.recognizeLines(image)
            let lines = ms(t)
            print("  old: document reader \(doc) ms + line reader \(lines) ms = \(doc + lines) ms")
            t = Date.now
            _ = try? await TextRecognizer.recognize(image, keepStructure: true)
            print("  new: both at once = \(ms(t)) ms")
        }
    }

    /// `Copycrab --smart-test` checks which pinches count as a place ("Duinbergen, Belgium"), prints each, then quits.
    static func smartCatches() -> Never {
        let places: [(String, Bool)] = [
            ("Duinbergen, Belgium", true), ("📍 Knokke-Heist, Belgium", true), ("Piran, Slovenia", true),
            ("Paris, France", true), ("São Paulo, Brazil", true), ("St. Moritz, Switzerland", true),
            ("Rio de Janeiro, brazil", true), ("New York, USA", true), ("Brighton, UK", true), ("Bruges, België", true),
            ("Hello, World", false), ("Thanks, Anna", false), ("Apple, Banana", false), ("Room 4, Belgium", false),
            ("Duinbergen,\nBelgium", false), ("Duinbergen, Belgium\nKnokke-Heist, Belgium", false),
            ("we went to Duinbergen, Belgium", false), ("duinbergen, Belgium", false),
            ("Paris, Texas, USA", false), ("Thanks, Chad", false), ("Hi, Jordan", false), ("Hello, Georgia", false),
        ]
        var failed = 0
        for (text, expected) in places {
            let smart = SmartCatch.whole(text)
            let isPlace = smart?.message.hasSuffix(" a place") == true
            if isPlace != expected { failed += 1 }
            print("\(isPlace == expected ? "ok  " : "FAIL") \(expected ? "place" : "not  ")  \(text.debugDescription) → \(smart.map { "\($0.message) · \($0.tip ?? "") · \($0.action?.title ?? "")" } ?? "plain text")")
        }
        print(failed == 0 ? "All \(places.count) passed" : "\(failed) of \(places.count) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
