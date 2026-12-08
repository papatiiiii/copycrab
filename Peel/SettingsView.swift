import SwiftUI
import ServiceManagement

enum Prefs {
    static var keepLineBreaks: Bool { UserDefaults.standard.object(forKey: "keepLineBreaks") as? Bool ?? true }
    static var keepStructure: Bool { UserDefaults.standard.object(forKey: "keepStructure") as? Bool ?? true }
    static var keepHistory: Bool { UserDefaults.standard.object(forKey: "keepHistory") as? Bool ?? true }
    static var playSound: Bool { UserDefaults.standard.object(forKey: "playSound") as? Bool ?? true }
}

struct SettingsView: View {
    @AppStorage("keepLineBreaks") private var keepLineBreaks = true
    @AppStorage("keepStructure") private var keepStructure = true
    @AppStorage("playSound") private var playSound = true
    @AppStorage("keepHistory") private var keepHistory = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Capture") {
                LabeledContent("Shortcut") {
                    Text("⇧⌘2")
                        .font(.system(.body, design: .rounded).weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Toggle("Play a sound when copied", isOn: $playSound)
            }
            Section("Text") {
                Toggle(isOn: $keepStructure) {
                    Text("Keep lists as lists")
                    Text("Bullets and numbers paste as real lists in Notes, Pages, Docs and Word.")
                }
                Toggle("Keep line breaks", isOn: $keepLineBreaks)
            }
            Section("General") {
                Toggle(isOn: $keepHistory) {
                    Text("Remember recent captures")
                    Text("Your last 10, in the menu. Stored only on this Mac.")
                }
                .onChange(of: keepHistory) { _, isOn in
                    if !isOn { CaptureHistory.shared.clear() }
                }
                Toggle("Open at login", isOn: $openAtLogin)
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
        .tint(Color(nsColor: .systemBlue))
        .frame(width: 380)
        .fixedSize()
    }
}
