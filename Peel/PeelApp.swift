import SwiftUI

/// Peel lives in the menu bar. There is no Dock icon and no main window.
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

    var body: some View {
        Button("Capture Text") {
            CaptureCoordinator.shared.start()
        }
        .keyboardShortcut("2", modifiers: [.command, .shift])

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
        // Global shortcut: ⌘⇧2 works from any app.
        hotKey = HotKey(keyCode: HotKey.key2, modifiers: HotKey.commandShift) {
            CaptureCoordinator.shared.start()
        }
    }
}
