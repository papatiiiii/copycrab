import SwiftUI
import ServiceManagement
import Carbon.HIToolbox

/// Copycrab lives in the menu bar. There is no Dock icon and no main window.
@main
struct PeelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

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

/// The menu bar crab. While collecting, it carries a tiny basket, like the cursor crab. (The count is in the menu.)
struct MenuBarLabel: View {
    @ObservedObject private var basket = Basket.shared

    var body: some View {
        if basket.isCollecting {
            Image(nsImage: Self.withBasket)
                .accessibilityLabel(basket.count == 1 ? "Copycrab, collecting, 1 pinch" : "Copycrab, collecting, \(basket.count) pinches")
        } else {
            Image("MenuBarIcon")
                .accessibilityLabel("Copycrab")
        }
    }

    /// The menu bar crab with a tiny basket hanging at its right claw, as one template image so it follows the menu bar's colour.
    static let withBasket: NSImage = {
        let crab = NSImage(named: "MenuBarIcon") ?? NSImage()
        let basketWidth: CGFloat = 8, overlap: CGFloat = 2.5
        let size = NSSize(width: crab.size.width + basketWidth - overlap, height: crab.size.height)
        let image = NSImage(size: size, flipped: true) { _ in
            crab.draw(in: NSRect(origin: .zero, size: crab.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            guard let c = NSGraphicsContext.current?.cgContext else { return true }
            // The basket sits at the bottom right, its handle under the crab's right claw.
            let x = crab.size.width - overlap, bottom = size.height - 0.5
            let handle = CGMutablePath()
            handle.move(to: CGPoint(x: x + 1.6, y: bottom - 4.6))
            handle.addCurve(to: CGPoint(x: x + basketWidth - 1.6, y: bottom - 4.6),
                            control1: CGPoint(x: x + 1.4, y: bottom - 9.4), control2: CGPoint(x: x + basketWidth - 1.4, y: bottom - 9.4))
            let tub = CGMutablePath()
            tub.move(to: CGPoint(x: x, y: bottom - 5))
            tub.addLine(to: CGPoint(x: x + basketWidth, y: bottom - 5))
            tub.addLine(to: CGPoint(x: x + basketWidth - 1.1, y: bottom - 0.6))
            tub.addQuadCurve(to: CGPoint(x: x + 1.1, y: bottom - 0.6), control: CGPoint(x: x + basketWidth / 2, y: bottom + 0.4))
            tub.closeSubpath()
            // Clear a thin gap round the basket so it reads apart from the crab's leg.
            c.setBlendMode(.clear)
            c.addPath(tub); c.setLineWidth(2.2); c.strokePath()
            c.setBlendMode(.normal)
            c.setFillColor(.black); c.setStrokeColor(.black); c.setLineCap(.round)
            c.addPath(tub); c.fillPath()
            c.addPath(handle); c.setLineWidth(1.2); c.strokePath()
            // One woven band cut across.
            c.setBlendMode(.clear)
            c.move(to: CGPoint(x: x + 0.8, y: bottom - 2.9)); c.addLine(to: CGPoint(x: x + basketWidth - 0.8, y: bottom - 2.9))
            c.setLineWidth(0.8); c.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

struct MenuContent: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var history = CaptureHistory.shared
    @AppStorage("keepHistory") private var keepHistory = true
    @ObservedObject private var stats = CrabStats.shared
    @ObservedObject private var shortcut = ShortcutStore.shared
    @ObservedObject private var basket = Basket.shared

    /// Today's captures if there are any, otherwise the most recent ones.
    private var catchOfTheDay: (title: String, entries: [CaptureHistory.Entry]) {
        let today = history.entries.filter { Calendar.current.isDateInToday($0.date) }
        return today.isEmpty ? ("Last Catch", Array(history.entries.prefix(5))) : ("Today’s Catch", Array(today.prefix(5)))
    }

    var body: some View {
        Button("Pinch Text") {
            CaptureCoordinator.shared.start()
        }
        .keyboardShortcut(shortcut.current.keyEquivalent ?? "2", modifiers: shortcut.current.eventModifiers)

        // Collect mode: each pinch adds to the basket instead of replacing what was copied.
        Toggle("Collect Pinches", isOn: Binding(get: { basket.isCollecting }, set: { _ in basket.toggle() }))
        if basket.isCollecting {
            Section(basket.count == 0 ? "Basket: empty, pinch away" : "Basket: \(basket.summary)") {
                if basket.count > 0 {
                    Button("Copy All Again") {
                        basket.copyAll()
                        Toast.show("Copied the basket", crab: .caught, tip: basket.summary, outfit: Toast.Outfit(basket: true))
                    }
                    Button("Take Out Last Pinch") {
                        basket.removeLast()
                        Toast.show(basket.count == 0 ? "Basket's empty" : "Took out the last pinch", crab: .caught,
                                   tip: basket.count == 0 ? nil : basket.summary, outfit: Toast.Outfit(basket: true))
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
        // For testing without the screen: Copycrab --read IMAGE prints what would be copied.
        if let flag = CommandLine.arguments.firstIndex(of: "--read"), CommandLine.arguments.count > flag + 1 {
            SelfTest.read(path: CommandLine.arguments[flag + 1])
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
                Basket.shared.showAdded(outfit: Toast.Outfit(basket: true))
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
        // Renamed from SnipSnip: point "Open at login" at this app instead of the old one (once).
        if !UserDefaults.standard.bool(forKey: "loginItemRenamed") {
            UserDefaults.standard.set(true, forKey: "loginItemRenamed")
            let service = SMAppService.mainApp
            if service.status == .enabled || service.status == .requiresApproval {
                try? service.unregister()
                try? service.register()
            }
        }
        // Load the crab's sounds now, so the first snip doesn't wait for them.
        CrabSounds.prepare()
        // Resting on a recent catch in the menu shows the whole snip beside it.
        CatchPreview.shared.start()
        // Global shortcut (⇧⌘2 unless changed in Settings) works from any app.
        ShortcutStore.shared.start()
    }
}
