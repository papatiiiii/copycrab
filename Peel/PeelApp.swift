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

    var body: some View {
        Button("Capture Text") {
            CaptureCoordinator.shared.start()
        }
        .keyboardShortcut("2", modifiers: [.command, .shift])

        // The last few captures, newest first. Click one to copy it again.
        if keepHistory && !history.entries.isEmpty {
            Divider()
            Section("Recent Captures") {
                ForEach(history.entries.prefix(5)) { entry in
                    Button(entry.title) {
                        Clipboard.write(entry.result, keepLineBreaks: Prefs.keepLineBreaks)
                        Toast.show(entry.result.hasLists ? "Copied as list" : "Copied", symbol: entry.result.hasLists ? "list.bullet" : "checkmark.circle.fill")
                    }
                }
                Button("Clear History") { history.clear() }
            }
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
            Task { @MainActor in Toast.show("Copied", symbol: "checkmark.circle.fill") }
        }
        // Global shortcut: ⌘⇧2 works from any app.
        hotKey = HotKey(keyCode: HotKey.key2, modifiers: HotKey.commandShift) {
            CaptureCoordinator.shared.start()
        }
    }
}
