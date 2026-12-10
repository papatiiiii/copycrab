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
    /// Fixes stray spaces, look-alike characters in numbers and the like. On unless turned off.
    static var tidyUp: Bool { UserDefaults.standard.object(forKey: "tidyUp") as? Bool ?? true }
    static var playSound: Bool { UserDefaults.standard.object(forKey: "playSound") as? Bool ?? true }
}

struct SettingsView: View {
    @State private var lineBreaks = Prefs.lineBreaks
    @AppStorage("keepStructure") private var keepStructure = true
    @AppStorage("playSound") private var playSound = true
    @AppStorage("keepHistory") private var keepHistory = true
    @AppStorage("tidyUp") private var tidyUp = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @ObservedObject private var access = ScreenAccess.shared

    var body: some View {
        Form {
            Section("Capture") {
                if !access.isGranted {
                    LabeledContent {
                        Button("Turn On…") { ScreenAccess.openSettings() }
                    } label: {
                        Label("Screen Recording is off", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Copycrab can't see your screen until it's on.")
                    }
                }
                LabeledContent("Shortcut") {
                    ShortcutRecorder()
                }
                Toggle(isOn: $playSound) {
                    Text("Crab sounds")
                    Text("A tap as you start a box, a snip when it's copied.")
                }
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
                Toggle(isOn: $tidyUp) {
                    Text("Tidy up text")
                    Text("Fixes stray spaces, split words and look-alike characters. Code is always kept exactly.")
                }
            }
            Section("General") {
                Toggle(isOn: $keepHistory) {
                    Text("Remember recent captures")
                    Text("Your last 15, in the menu. Stored only on this Mac.")
                }
                .onChange(of: keepHistory) { _, isOn in
                    if !isOn { CaptureHistory.shared.clear() }
                }
                LabeledContent("Welcome tour") {
                    Button("Show Again") { Welcome.show() }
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
