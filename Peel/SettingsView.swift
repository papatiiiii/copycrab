import SwiftUI
import ServiceManagement

enum Prefs {
    static var keepLineBreaks: Bool { UserDefaults.standard.object(forKey: "keepLineBreaks") as? Bool ?? true }
    static var keepStructure: Bool { UserDefaults.standard.object(forKey: "keepStructure") as? Bool ?? true }
    static var keepHistory: Bool { UserDefaults.standard.object(forKey: "keepHistory") as? Bool ?? true }
    static var keepSlovenianAccents: Bool { UserDefaults.standard.object(forKey: "keepSlovenianAccents") as? Bool ?? true }
    static var playSound: Bool { UserDefaults.standard.object(forKey: "playSound") as? Bool ?? true }
}

struct SettingsView: View {
    @AppStorage("keepLineBreaks") private var keepLineBreaks = true
    @AppStorage("keepStructure") private var keepStructure = true
    @AppStorage("playSound") private var playSound = true
    @AppStorage("keepSlovenianAccents") private var keepSlovenianAccents = true
    @AppStorage("keepHistory") private var keepHistory = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                LabeledContent("Capture shortcut") {
                    Text("⌃⌥⌘T").monospaced()
                }
            }
            Section {
                Toggle(isOn: $keepStructure) {
                    Text("Keep lists as lists")
                    Text("Bullets and numbers paste as real lists in Notes, Pages, Docs and Word.")
                }
                Toggle("Keep line breaks", isOn: $keepLineBreaks)
                Toggle(isOn: $keepSlovenianAccents) {
                    Text("Keep Slovenian accents")
                    Text("Reads č, š and ž reliably. Uses Czech, which shares them, since macOS has no Slovenian.")
                }
                Toggle("Play a sound when text is copied", isOn: $playSound)
                Toggle(isOn: $keepHistory) {
                    Text("Keep a history of captures")
                    Text("Your last 10 captures, in the menu. Stored only on this Mac.")
                }
                .onChange(of: keepHistory) { _, isOn in
                    if !isOn { CaptureHistory.shared.clear() }
                }
            }
            Section {
                Toggle("Open SnipSnip at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, isOn in
                        do {
                            if isOn {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize()
    }
}
