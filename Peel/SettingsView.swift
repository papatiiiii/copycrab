import SwiftUI
import ServiceManagement

enum Prefs {
    /// Smart unless chosen otherwise (someone who had turned "Keep line breaks" off gets one line).
    static var lineBreaks: LineBreaks {
        if let raw = UserDefaults.standard.string(forKey: "lineBreaks"), let mode = LineBreaks(rawValue: raw) { return mode }
        return UserDefaults.standard.object(forKey: "keepLineBreaks") as? Bool == false ? .join : .smart
    }
    static var keepStructure: Bool { UserDefaults.standard.object(forKey: "keepStructure") as? Bool ?? true }
    static var keepHistory: Bool { UserDefaults.standard.object(forKey: "keepHistory") as? Bool ?? true }
    static var playSound: Bool { UserDefaults.standard.object(forKey: "playSound") as? Bool ?? true }
    static var footsteps: Bool { UserDefaults.standard.bool(forKey: "footsteps") }
}

struct SettingsView: View {
    @State private var lineBreaks = Prefs.lineBreaks
    @AppStorage("keepStructure") private var keepStructure = true
    @AppStorage("playSound") private var playSound = true
    @AppStorage("footsteps") private var footsteps = false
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
                Toggle(isOn: $playSound) {
                    Text("Crab sounds")
                    Text("A tap when you start a box, snip-snip when it's copied.")
                }
                Toggle(isOn: $footsteps) {
                    Text("Crab footsteps")
                    Text("Faint little steps while you drag.")
                }
                .disabled(!playSound)
            }
            Section("Text") {
                Toggle(isOn: $keepStructure) {
                    Text("Keep lists as lists")
                    Text("Bullets and numbers paste as real lists in Notes, Pages, Docs and Word.")
                }
                Picker(selection: $lineBreaks) {
                    Text("Smart").tag(LineBreaks.smart)
                    Text("Keep all").tag(LineBreaks.keep)
                    Text("One line").tag(LineBreaks.join)
                } label: {
                    Text("Line breaks")
                    Text("Smart joins lines that only wrapped. Hold ⇧ while dragging for a one-liner.")
                }
                .onChange(of: lineBreaks) { _, mode in UserDefaults.standard.set(mode.rawValue, forKey: "lineBreaks") }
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
        .safeAreaInset(edge: .bottom) {
            Link("Sounds: “Crab.wav” by augdog, freesound.org · CC BY 4.0",
                 destination: URL(string: "https://freesound.org/s/201228/")!)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 10)
        }
        .tint(Color(nsColor: .systemBlue))
        .frame(width: 380)
        .fixedSize()
    }
}
