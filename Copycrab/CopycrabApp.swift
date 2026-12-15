import SwiftUI
import Carbon.HIToolbox

/// Copycrab lives in the menu bar. There is no Dock icon and no main window.
@main
struct CopycrabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Self.bringOverOldSettings()
    }

    /// Copycrab's app ID used to be app.snipsnip.SnipSnip. The first time it runs under the new ID,
    /// copy the settings across (the shortcut was saved as "snipShortcut"), so nothing resets.
    private static func bringOverOldSettings() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "settingsBroughtOver") else { return }
        defaults.set(true, forKey: "settingsBroughtOver")
        guard let old = defaults.persistentDomain(forName: "app.snipsnip.SnipSnip") else { return }
        for (key, value) in old where !key.hasPrefix("NS") && !key.hasPrefix("Apple") && key != "loginItemRenamed" {
            let newKey = key == "snipShortcut" ? "shortcut" : key
            if defaults.object(forKey: newKey) == nil { defaults.set(value, forKey: newKey) }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            MenuBarLabel()
        }
        Settings {
            SettingsView()
        }
    }
}

/// The menu bar crab. While collecting, a little basket hangs from its right claw (tools/make-menu-bar-basket.swift). The count is in the menu.
struct MenuBarLabel: View {
    @ObservedObject private var basket = Basket.shared

    var body: some View {
        if basket.isCollecting {
            Image("MenuBarBasket")
                .accessibilityLabel(basket.count == 1 ? "Copycrab, collecting, 1 pinch" : "Copycrab, collecting, \(basket.count) pinches")
        } else {
            Image("MenuBarIcon")
                .accessibilityLabel("Copycrab")
        }
    }
}

struct MenuContent: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var history = CaptureHistory.shared
    @AppStorage("keepHistory") private var keepHistory = true
    @ObservedObject private var stats = CrabStats.shared
    @ObservedObject private var shortcut = ShortcutStore.shared
    @ObservedObject private var basket = Basket.shared
    @ObservedObject private var access = ScreenAccess.shared

    /// Today's captures if there are any, otherwise the most recent ones.
    private var catchOfTheDay: (title: String, entries: [CaptureHistory.Entry]) {
        let today = history.entries.filter { Calendar.current.isDateInToday($0.date) }
        return today.isEmpty ? ("Last Catch", Array(history.entries.prefix(5))) : ("Today’s Catch", Array(today.prefix(5)))
    }

    var body: some View {
        // Without Screen Recording nothing can be pinched: say so first, with the way to fix it.
        if !access.isGranted {
            Button {
                ScreenAccess.openSettings()
            } label: {
                Label("Turn On Screen Recording…", systemImage: "exclamationmark.triangle.fill")
            }
            Divider()
        }
        Button("Pinch Text") {
            // After the menu has closed, so closing it doesn't put the normal pointer back over the crab.
            DispatchQueue.main.async { CaptureCoordinator.shared.start() }
        }
        .keyboardShortcut(shortcut.current.keyEquivalent ?? "2", modifiers: shortcut.current.eventModifiers)

        // Collect mode: each pinch adds to the basket instead of replacing what was copied.
        // Switching it on goes straight into the first pinch, just like Pinch Text.
        Toggle("Collect Pinches", isOn: Binding(get: { basket.isCollecting }, set: { on in
            if on {
                basket.start(notice: false)
                DispatchQueue.main.async { CaptureCoordinator.shared.start() }
            } else {
                basket.stop()
            }
        }))
        if basket.isCollecting {
            Section(basket.count == 0 ? "Basket: empty, pinch away" : "Basket: \(basket.summary)") {
                if basket.count > 0 {
                    Button("Remove Last Pinch") {
                        basket.removeLast()
                        Toast.show(basket.count == 0 ? "Basket's empty" : "Took out the last pinch", crab: .caught,
                                   tip: basket.count == 0 ? nil : basket.summary, outfit: basket.outfit)
                    }
                }
                Button("Done Collecting") { basket.stop() }
            }
        }

        // The last few captures, newest first. Click one to copy it again.
        if keepHistory && !history.entries.isEmpty {
            Divider()
            Section(catchOfTheDay.title) {
                ForEach(catchOfTheDay.entries) { entry in
                    CatchRow(entry: entry)
                }
                // Everything else that's kept, one hover away.
                let shown = Set(catchOfTheDay.entries.map(\.id))
                let older = history.entries.filter { !shown.contains($0.id) }
                // Clear History lives here too, away from the rows you click to copy.
                Menu("Older") {
                    if older.isEmpty {
                        Button("Nothing older yet") {}
                            .disabled(true)
                    }
                    ForEach(older) { entry in
                        CatchRow(entry: entry)
                    }
                    Divider()
                    Button("Clear History") { history.clear() }
                }
            }
        }

        if let line = stats.line {
            Divider()
            // One quiet grey line. (A disabled button: a plain menu item with the usual row height.)
            Button(line) {}
                .disabled(true)
        }

        Divider()
        appButtons
    }

    @ViewBuilder private var appButtons: some View {
        Button("Welcome to Copycrab…") {
            Welcome.show()
        }

        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        Button("Quit Copycrab") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

/// One recent catch in the menu: a click copies it. Resting on it shows the whole snip beside the menu.
struct CatchRow: View {
    let entry: CaptureHistory.Entry

    var body: some View {
        Button(entry.title) {
            if let link = LinkSnip.link(in: entry.result) {
                Clipboard.write(link.text)
                Toast.show("Copied link", crab: .caught, tip: link.domain, action: CaptureCoordinator.open(link.url, title: "Open"))
                return
            }
            if entry.result.hasTables {
                Clipboard.write(entry.result, lineBreaks: .smart)
                Toast.show("Copied table", crab: .caught, tip: CaptureCoordinator.tableSize(entry.result),
                           action: CaptureCoordinator.asText(entry.result))
                return
            }
            Clipboard.write(entry.result, lineBreaks: Prefs.lineBreaks)
            Toast.show(entry.result.hasLists ? "Copied as list" : "Copied", crab: .caught,
                       action: CaptureCoordinator.noticeAction(for: entry.result, copiedAs: Prefs.lineBreaks))
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        // For trying it again: the next capture plays Crabby's first-ever entrance.
        if CommandLine.arguments.contains("--meet-crabby") { Greeting.forgetFirstMeeting() }
        // For checking the look: Copycrab --capture-test starts a capture a second after launch.
        if CommandLine.arguments.contains("--capture-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { CaptureCoordinator.shared.start() }
        }
        // For testing without the screen: Copycrab --read IMAGE prints what would be copied.
        if let flag = CommandLine.arguments.firstIndex(of: "--read"), CommandLine.arguments.count > flag + 1 {
            SelfTest.read(path: CommandLine.arguments[flag + 1])
            return
        }
        // Copycrab --smart-test prints which pinches count as a place, then quits.
        if CommandLine.arguments.contains("--smart-test") { SelfTest.smartCatches() }
        // Copycrab --pin-ocr-test [DIR] reads the welcome film's stacked place title and prints what comes out, then quits.
        if let flag = CommandLine.arguments.firstIndex(of: "--pin-ocr-test") {
            let dir = CommandLine.arguments.count > flag + 1 ? CommandLine.arguments[flag + 1] : nil
            Task { @MainActor in await SelfTest.pinOCR(saveTo: dir); exit(0) }
            return
        }
        if CommandLine.arguments.contains("--shortcut-test") {
            let cmdShift = NSEvent.ModifierFlags([.command, .shift]).rawValue
            for (name, code) in [("2", kVK_ANSI_2), ("3", kVK_ANSI_3), ("A", kVK_ANSI_A), ("F5", kVK_F5), ("Space", kVK_Space)] {
                let s = Shortcut(keyCode: UInt32(code), modifiers: cmdShift)
                print("\(name): \(s.display)  system: \(s.isUsedBySystem)  menu key: \(s.keyEquivalent.map { String($0.character) } ?? "-")")
            }
            let taken = HotKey(keyCode: UInt32(kVK_ANSI_2), modifiers: Shortcut.standard.carbonModifiers) {}
            print("⇧⌘2 free for this test copy: \(taken != nil)")
            exit(0)
        }
        // For checking the look: Copycrab --show-preview IMAGE shows the menu's preview card for that picture.
        if let flag = CommandLine.arguments.firstIndex(of: "--show-preview"), CommandLine.arguments.count > flag + 1 {
            let path = CommandLine.arguments[flag + 1]
            Task { @MainActor in
                guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let result = try? await TextRecognizer.recognize(image, keepStructure: true) else { return }
                CatchPreview.shared.debugShow(result)
            }
            return
        }
        // For timing: Copycrab --bench IMAGE times screen capture and both ways of running recognition.
        if let flag = CommandLine.arguments.firstIndex(of: "--bench"), CommandLine.arguments.count > flag + 1 {
            Task { @MainActor in await SelfTest.bench(path: CommandLine.arguments[flag + 1]); exit(0) }
            return
        }
        if CommandLine.arguments.contains("--snip-test") {
            Task { @MainActor in
                ScreenGrabber.prepare()
                CrabSounds.wake()
                try? await Task.sleep(for: .seconds(1))
                CaptureCoordinator.shared.finishForTest()
            }
        }
        // For checking collect mode: Copycrab --basket-demo starts collecting and adds two pinches.
        if CommandLine.arguments.contains("--basket-demo") {
            Task { @MainActor in
                Basket.shared.start()
                try? await Task.sleep(for: .seconds(1.5))
                Basket.shared.add("Invoice #4471, due 12 January")
                Basket.shared.add("Acme Ltd\n22 Harbour Street\nBristol")
                Basket.shared.showAdded(outfit: Basket.shared.outfit)
            }
        }
        // For checking the look: Copycrab --show-toast shows the "Copied" pill once at launch.
        if CommandLine.arguments.contains("--show-toast") {
            Task { @MainActor in
                if CommandLine.arguments.contains("--pending") {
                    Toast.showPending("Pinching…")
                    try? await Task.sleep(for: .seconds(1.5))
                }
                if CommandLine.arguments.contains("--table") {
                    Toast.show("Pinched a table", crab: .caught, tip: "4 × 6", action: Toast.Action(title: "As text") { "Copied as text ✓" })
                    return
                }
                if let i = CommandLine.arguments.firstIndex(of: "--smart"), i + 1 < CommandLine.arguments.count {
                    let text = CommandLine.arguments[i + 1].replacingOccurrences(of: "\\n", with: "\n")
                    if let smart = SmartCatch.whole(text) {
                        Toast.show(smart.message, crab: .caught, tip: smart.tip, action: smart.action, swatch: smart.swatch)
                    } else {
                        Toast.show("Nabbed 4 words", crab: .caught, tip: SmartCatch.total(of: text), action: SmartCatch.firstAction(in: text))
                    }
                    return
                }
                if CommandLine.arguments.contains("--link") {
                    Toast.show("Pinched a link", crab: .caught, tip: "github.com", action: Toast.Action(title: "Open") { "Opened ✓" })
                    return
                }
                let which = CommandLine.arguments.contains("--sad") ? ToastCrab.sad : CommandLine.arguments.contains("--dance") ? .dance : .caught
                Toast.show(CommandLine.arguments.contains("--long") ? Quips.noPermission : which == .sad ? Quips.noText : "Pinched 12 words", crab: which,
                           tip: which == .dance ? Quips.crabSpotted : which == .caught ? "Tip: hold ⇧ while dragging for a one-liner" : nil,
                           action: which == .sad ? nil : Toast.Action(title: "One line") { "One line ✓" })
            }
        }
        // Load the crab's sounds now, so the first snip doesn't wait for them.
        CrabSounds.prepare()
        // And read a tiny picture in the background, so the first pinch doesn't wait for Vision's models.
        TextRecognizer.warmUp()
        Clipboard.warmUp()
        // Resting on a recent catch in the menu shows the whole snip beside it.
        CatchPreview.shared.start()
        // Global shortcut (⇧⌘2 unless changed in Settings) works from any app.
        ShortcutStore.shared.start()
        // The welcome steps: on first launch, or straight away with --welcome [STEP] (1 to 3) for checking the look.
        let args = CommandLine.arguments
        // For checking the look: --home-walk sends Crabby from the middle of the screen to the menu bar.
        if let flag = args.firstIndex(of: "--render-trydemo"), args.count > flag + 1 {
            renderTryDemoFilm(to: args[flag + 1])
            NSApp.terminate(nil)
        } else if let flag = args.firstIndex(of: "--render-confetti"), args.count > flag + 1 {
            renderConfettiFilm(to: args[flag + 1])
            NSApp.terminate(nil)
        } else if let flag = args.firstIndex(of: "--render-beach-styles"), args.count > flag + 1 {
            Task { @MainActor in
                await renderBeachStyles(to: args[flag + 1])
                NSApp.terminate(nil)
            }
        } else if let flag = args.firstIndex(of: "--render-beach-refine"), args.count > flag + 1 {
            Task { @MainActor in
                await renderBeachRefinements(to: args[flag + 1])
                NSApp.terminate(nil)
            }
        } else if let flag = args.firstIndex(of: "--render-beach-sleek"), args.count > flag + 1 {
            Task { @MainActor in
                await renderBeachRefinements(to: args[flag + 1], sleek: true)
                NSApp.terminate(nil)
            }
        } else if let flag = args.firstIndex(of: "--render-film"), args.count > flag + 1 {
            Task { @MainActor in
                await welcomeFilmReady()   // the beach video's frames, cut from the clip first
                renderWelcomeFilm(to: args[flag + 1], fps: args.count > flag + 2 ? Double(args[flag + 2]) ?? 30 : 30,
                                  skipHello: args.contains("--no-hello"))
                NSApp.terminate(nil)
            }
        } else if args.contains("--home-walk"), let screen = NSScreen.main {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))   // the menu bar icon appears just after launch
                HomeWalk.run(from: CGPoint(x: screen.frame.midX, y: screen.frame.midY + 120))
            }
        } else if let flag = args.firstIndex(of: "--welcome") {
            let step = args.count > flag + 1 ? Int(args[flag + 1]) ?? 1 : 1
            Welcome.show(step: max(0, min(2, step - 1)))
            if args.contains("--welcome-confetti") { Welcome.throwConfetti() }
            // --welcome 3 --welcome-pinched shows the try-it step after a pinch, with the ⌥ trick tried.
            if args.contains("--welcome-pinched") {
                Welcome.noticePinch("Crabs walk sideways")
                Welcome.noticePinch("Crabs walk sideways", secret: true)
            }
        } else if !args.dropFirst().contains(where: { $0.hasPrefix("--") }) {
            Welcome.showIfNeeded()
        }
    }
}
