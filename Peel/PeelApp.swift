import SwiftUI

/// SnipSnip lives in the menu bar. There is no Dock icon and no main window.
@main
struct PeelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            Image("MenuBarIcon")
                .accessibilityLabel("SnipSnip")
        }
        Settings {
            SettingsView()
        }
    }
}

struct MenuContent: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var history = CaptureHistory.shared
    @AppStorage("keepHistory") private var keepHistory = true
    @ObservedObject private var stats = CrabStats.shared

    /// Today's captures if there are any, otherwise the most recent ones.
    private var catchOfTheDay: (title: String, entries: [CaptureHistory.Entry]) {
        let today = history.entries.filter { Calendar.current.isDateInToday($0.date) }
        return today.isEmpty ? ("Last Catch", Array(history.entries.prefix(5))) : ("Today’s Catch", Array(today.prefix(5)))
    }

    var body: some View {
        Button("Snip Text") {
            CaptureCoordinator.shared.start()
        }
        .keyboardShortcut("2", modifiers: [.command, .shift])

        // The last few captures, newest first. Click one to copy it again.
        if keepHistory && !history.entries.isEmpty {
            Divider()
            Section(catchOfTheDay.title) {
                ForEach(catchOfTheDay.entries) { entry in
                    CatchRow(entry: entry)
                }
                Button("Clear History") { history.clear() }
            }
        }

        if let line = stats.line {
            Divider()
            Text(line)
        }

        Divider()

        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        Button("Quit SnipSnip") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

/// One recent catch in the menu. A click copies it. Holding ⌥ turns the row into "Copy as One Line",
/// holding ⌘ into "Open Link" (or "Search the Web" when there's no link). Hovering shows the whole snip,
/// with those two hints at the end.
struct CatchRow: View {
    let entry: CaptureHistory.Entry

    var body: some View {
        let row = Button {
            Clipboard.write(entry.result, lineBreaks: Prefs.lineBreaks)
            Toast.show(entry.result.hasLists ? "Copied as list" : "Copied", crab: .caught,
                       action: CaptureCoordinator.otherVersion(of: entry.result, copiedAs: Prefs.lineBreaks))
        } label: {
            // macOS shows the second line as a small grey subtitle.
            Text(entry.title)
            Text(entry.whenSnipped)
        }
        .help(entry.preview + "\n\n⌥ copy as one line   ⌘ " + (entry.link != nil ? "open link" : "search the web"))

        if #available(macOS 15.0, *) {
            row
                .modifierKeyAlternate(.option) {
                    Button {
                        Clipboard.write(entry.result, lineBreaks: .join)
                        Toast.show("Copied as a one-liner", crab: .caught)
                    } label: {
                        Text("Copy as One Line")
                        Text(entry.title)
                    }
                }
                .modifierKeyAlternate(.command) {
                    if let link = entry.link {
                        Button {
                            NSWorkspace.shared.open(link)
                        } label: {
                            Text("Open Link")
                            Text(link.host() ?? link.absoluteString)
                        }
                    } else {
                        Button {
                            WebSearch.search(entry.result.plainText(lineBreaks: .join))
                        } label: {
                            Text("Search the Web")
                            Text(entry.title)
                        }
                    }
                }
        } else {
            row
        }
    }
}

/// Searches the web with the Mac's own search (Safari's search engine setting), in the default browser.
enum WebSearch {
    @MainActor
    static func search(_ text: String) {
        let query = String(text.prefix(500))
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(query, forType: .string)
        if NSPerformService("Search With Google", pasteboard) { return }
        var components = URLComponents(string: "https://www.google.com/search")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        if let url = components.url { NSWorkspace.shared.open(url) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // For testing without the screen: SnipSnip --read IMAGE prints what would be copied.
        if let flag = CommandLine.arguments.firstIndex(of: "--read"), CommandLine.arguments.count > flag + 1 {
            SelfTest.read(path: CommandLine.arguments[flag + 1])
            return
        }
        // For checking the look: SnipSnip --show-toast shows the "Copied" pill once at launch.
        if CommandLine.arguments.contains("--show-toast") {
            Task { @MainActor in
                let which = CommandLine.arguments.contains("--sad") ? ToastCrab.sad : CommandLine.arguments.contains("--dance") ? .dance : .caught
                Toast.show(CommandLine.arguments.contains("--long") ? Quips.noPermission : which == .sad ? Quips.noText : "Snipped 12 words", crab: which,
                           tip: which == .dance ? Quips.crabSpotted : which == .caught ? "Tip: hold ⇧ while dragging for a one-liner" : nil,
                           action: which == .sad ? nil : Toast.Action(title: "One line") { "One line ✓" })
            }
        }
        // Global shortcut: ⌘⇧2 works from any app.
        hotKey = HotKey(keyCode: HotKey.key2, modifiers: HotKey.commandShift) {
            CaptureCoordinator.shared.start()
        }
    }
}
