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

    /// `Copycrab --song-ocr-test [DIR]` draws the welcome film's crab stream with its now-playing card (♪ / Sidestep Shuffle /
    /// The Pinchers), at 1× and 2×, cropped to Crabby's box and as the whole picture, reads each the way a pinch does, and
    /// prints what comes out, what's copied and what the notice would say. With DIR it also saves the pictures there.
    @MainActor
    static func songOCR(saveTo dir: String?) async {
        for tight in [true, false] {
            for scale in [1.0, 2.0] {
                let name = "\(tight ? "box" : "picture")@\(Int(scale))x"
                guard let image = await songTagImage(scale: scale, tight: tight) else { print("\(name): couldn't draw"); continue }
                if let dir {
                    let rep = NSBitmapImageRep(cgImage: image)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
                }
                print("=== \(name) (\(image.width)×\(image.height) px) ===")
                let lines = (try? TextRecognizer.recognizeLines(image)) ?? []
                print("  line reader: \(lines.map(\.text))")
                guard let result = try? await TextRecognizer.recognize(image, keepStructure: true) else { print("  failed"); continue }
                for mode in LineBreaks.allCases {
                    print("  \(mode): \(result.plainText(lineBreaks: mode).debugDescription)")
                }
                let text = result.plainText(lineBreaks: .keep)
                let smart = SmartCatch.whole(text)
                print("  catch: \(smart.map { "\($0.message) · \($0.tip ?? "")" } ?? "plain text")")
                print("  copies (\(Prefs.lineBreaks)): \(SmartCatch.placeCopy(result.plainText(lineBreaks: Prefs.lineBreaks)).debugDescription)")
                let action = CaptureCoordinator.noticeAction(for: result, copiedAs: Prefs.lineBreaks)
                print("  notice: <verb> \(CrabStats.wordCount(result)) words · tip \(SmartCatch.total(of: text) ?? "none") · action \(action?.title ?? "none")")
            }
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
            // Stacked like a travel title, and what Vision made of one (📍 / Duinbergen / Belgium), back when the welcome film had it:
            // it drops the pin, and at 1× can add a stray dash or colon to a line ("Belgium-", "Belgium:", "Duinbergen-").
            ("Duinbergen\nBelgium", true), ("📍\nDuinbergen\nBelgium", true), ("Duinbergen\nBelgium-", true),
            ("Duinbergen\nBelgium:", true), ("Duinbergen-\nBelgium", true), ("Duinbergen Belgium", true), ("📍 Duinbergen Belgium", true),
            ("Q\nDuinbergen\nBelgium", true), ("•\nDuinbergen\nBelgium", true), ("@\nKnokke-Heist\nBelgium", true),
            ("📍 Duinbergen\nBelgium", true), ("Duinbergen\nBELGIUM", true), ("Duinbergen\n📍 BELGIUM", true), ("Duinbergen\nT BELGIUM", true), ("Duinbergen\n† BELGIUM", true), ("Duinbergen\nA Belgium trip", false), ("Knokke-Heist\nBelgium", true), ("New York USA", true), ("Rio de Janeiro Brazil", true),
            ("Hello\nWorld", false), ("Thanks\nChad", false), ("Hi\nJordan", false), ("Duinbergen\nBeach day", false),
            ("Duinbergen\nBelgium\nNorth Sea", false), ("📍\nHello\nWorld", false), ("Ab\nDuinbergen\nBelgium", false),
            ("Room 4\nBelgium", false), ("Visit Belgium", false), ("Air France", false), ("New Mexico", false),
            ("Papua New Guinea", false), ("South Korea", false), ("Hello Georgia", false), ("Thanks Chad", false),
            ("Duinbergen Belgium is lovely", false), ("Duinbergen Belgium Knokke Heist", false), ("duinbergen\nBelgium", false),
        ]
        var failed = 0
        for (text, expected) in places {
            let smart = SmartCatch.whole(text)
            let isPlace = smart?.message.hasSuffix(" a place") == true
            if isPlace != expected { failed += 1 }
            print("\(isPlace == expected ? "ok  " : "FAIL") \(expected ? "place" : "not  ")  \(text.debugDescription) → \(smart.map { "\($0.message) · \($0.tip ?? "") · \($0.action?.title ?? "")" } ?? "plain text")")
        }
        // The tip is always "Place, Country"; what's copied loses only the reader's noise around a place.
        let tips: [(String, String)] = [("📍\nDuinbergen\nBelgium", "Duinbergen, Belgium"), ("Duinbergen\nBelgium-", "Duinbergen, Belgium"),
                                         ("Duinbergen Belgium", "Duinbergen, Belgium"), ("Q\nDuinbergen\nBelgium", "Duinbergen, Belgium"),
                                         ("📍 Knokke-Heist, Belgium", "Knokke-Heist, Belgium"), ("New York USA", "New York, USA"),
                                         ("Duinbergen\nBELGIUM", "Duinbergen, Belgium"), ("Duinbergen\n📍 BELGIUM", "Duinbergen, Belgium"), ("Duinbergen\nT BELGIUM", "Duinbergen, Belgium")]
        let copies: [(String, String)] = [("📍\nDuinbergen\nBelgium", "Duinbergen\nBelgium"), ("Q\nDuinbergen\nBelgium", "Duinbergen\nBelgium"),
                                           ("Duinbergen\nBelgium-", "Duinbergen\nBelgium"), ("Duinbergen\nBelgium", "Duinbergen\nBelgium"),
                                           ("Duinbergen-\nBelgium", "Duinbergen\nBelgium"), ("St. Moritz\nSwitzerland.", "St. Moritz\nSwitzerland."),
                                           ("Q Duinbergen Belgium", "Duinbergen Belgium"), ("Duinbergen Belgium:", "Duinbergen Belgium"),
                                           ("📍 Knokke-Heist, Belgium", "📍 Knokke-Heist, Belgium"), ("Hello\nWorld", "Hello\nWorld"),
                                           ("@\nHello\nWorld", "@\nHello\nWorld"),
                                           ("Duinbergen\nT BELGIUM", "Duinbergen\nBELGIUM"), ("Duinbergen\n•BELGIUM", "Duinbergen\nBELGIUM"), ("Duinbergen\n📍 BELGIUM", "Duinbergen\n📍 BELGIUM")]
        var checks = places.count
        for (text, tip) in tips {
            checks += 1
            let got = SmartCatch.whole(text)?.tip
            if got != tip { failed += 1 }
            print("\(got == tip ? "ok  " : "FAIL") tip    \(text.debugDescription) → \(got.debugDescription)")
        }
        for (text, copy) in copies {
            checks += 1
            let got = SmartCatch.placeCopy(text)
            if got != copy { failed += 1 }
            print("\(got == copy ? "ok  " : "FAIL") copy   \(text.debugDescription) → \(got.debugDescription)")
        }
        print(failed == 0 ? "All \(checks) passed" : "\(failed) of \(checks) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
