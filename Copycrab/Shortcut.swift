import AppKit
import Carbon.HIToolbox
import SwiftUI
import os

extension Logger {
    static let shortcut = Logger(subsystem: "app.copycrab", category: "shortcut")
}

/// The shortcut that starts a snip: ⇧⌘2 unless you picked another one in Settings.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    /// NSEvent modifier flags (only ⌃ ⌥ ⇧ ⌘ are kept).
    var modifiers: UInt

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
    static let relevant: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: UInt32, modifiers: UInt) {
        self.keyCode = keyCode
        self.modifiers = NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevant).rawValue
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    static func isModifierKey(_ code: UInt16) -> Bool {
        [kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption,
         kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function].contains(Int(code))
    }

    /// A shortcut needs ⌘, ⌥ or ⌃, so a plain key (or ⇧ + key) can't take over typing.
    var hasCommandLikeModifier: Bool { !flags.intersection([.command, .option, .control]).isEmpty }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    /// "⌃⌥⇧⌘K", with the key as your keyboard layout prints it.
    var display: String {
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + keyName
    }

    private static let specialNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]

    var keyName: String {
        if let name = Self.specialNames[Int(keyCode)] { return name }
        return (Self.character(for: keyCode) ?? "?").uppercased()
    }

    /// For the menu item, so "Pinch Text" shows the same shortcut.
    var keyEquivalent: KeyEquivalent? {
        switch Int(keyCode) {
        case kVK_Space: return .space
        case kVK_Return: return .return
        case kVK_Tab: return .tab
        case kVK_Delete: return .delete
        case kVK_ForwardDelete: return .deleteForward
        case kVK_LeftArrow: return .leftArrow
        case kVK_RightArrow: return .rightArrow
        case kVK_UpArrow: return .upArrow
        case kVK_DownArrow: return .downArrow
        case kVK_Home: return .home
        case kVK_End: return .end
        case kVK_PageUp: return .pageUp
        case kVK_PageDown: return .pageDown
        default: break
        }
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        if let index = functionKeys.firstIndex(of: Int(keyCode)), let scalar = UnicodeScalar(NSF1FunctionKey + index) {
            return KeyEquivalent(Character(scalar))
        }
        guard let char = Self.character(for: keyCode)?.lowercased().first else { return nil }
        return KeyEquivalent(char)
    }

    var eventModifiers: SwiftUI.EventModifiers {
        var result: SwiftUI.EventModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }

    /// The character a key types on the current keyboard layout, without modifiers ("2", "a", "é").
    private static func character(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    /// Whether macOS itself uses this combination (screenshots, Spotlight, Mission Control…), as set in
    /// System Settings › Keyboard › Keyboard Shortcuts.
    var isUsedBySystem: Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let list = unmanaged?.takeRetainedValue() as? [[String: Any]] else { return false }
        let mine = carbonModifiers
        return list.contains { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int,
                  let mods = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return false }
            let relevant = UInt32(cmdKey | optionKey | controlKey | shiftKey)
            return UInt32(code) == keyCode && (UInt32(mods) & relevant) == mine
        }
    }
}

/// Keeps the shortcut registered with macOS and remembered between launches.
@MainActor
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()
    @Published private(set) var current: Shortcut
    private var hotKey: HotKey?
    private let key = "snipShortcut"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            current = saved
        } else {
            current = .standard
        }
    }

    /// Registers the saved shortcut (at launch). Falls back to ⇧⌘2 if it can't be had.
    func start() {
        if !register(current) && current != .standard {
            current = .standard
            save()
            _ = register(current)
        }
    }

    enum Problem: Equatable { case needsModifier, usedBySystem, usedByAnotherApp, taken(Shortcut), tookFocus }

    /// Switches to a new shortcut, or explains why not (and keeps the old one).
    func change(to shortcut: Shortcut) -> Problem? {
        guard shortcut.hasCommandLikeModifier else { return .needsModifier }
        guard shortcut != current else { resume(); return nil }
        if shortcut.isUsedBySystem { resume(); return .usedBySystem }
        hotKey = nil
        guard register(shortcut) else { _ = register(current); return .usedByAnotherApp }
        current = shortcut
        save()
        return nil
    }

    /// While recording a new one, the old shortcut is let go, so pressing it again can be recorded.
    func pause() { hotKey = nil }
    func resume() { if hotKey == nil { _ = register(current) } }

    private func register(_ shortcut: Shortcut) -> Bool {
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) {
            CaptureCoordinator.shared.start()
        }
        if hotKey == nil { return false }
        return true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(current) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Settings' shortcut field: click it, press the new combination. Esc cancels.
struct ShortcutRecorder: View {
    @ObservedObject private var store = ShortcutStore.shared
    @State private var recording = false
    @State private var problem: ShortcutStore.Problem?
    @State private var monitor: Any?
    @State private var resignObserver: Any?
    @State private var poll: Timer?
    /// Keys whose key-down reached the recorder. A key-up without one means something grabbed the
    /// combination first (macOS or another app): those never get to the recorder at all.
    @State private var keysDown: Set<UInt16> = []
    /// The welcome window's version: listening straight away, centred, no "Esc to cancel" line,
    /// and `onEnd` once a new shortcut is set or Esc is pressed.
    var compact = false
    var onEnd: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: compact ? .center : .trailing, spacing: 3) {
            HStack(spacing: 6) {
                Button(action: toggle) {
                    Text(recording ? "Press keys…" : store.current.display)
                        .font(.system(.body, design: .rounded).weight(.medium))
                        .frame(minWidth: 86)
                }
                .buttonStyle(.bordered)
                .tint(recording ? Color(nsColor: .systemBlue) : nil)
                if store.current != .standard && !recording {
                    Button {
                        problem = store.change(to: .standard)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Back to ⇧⌘2")
                }
            }
            if let problem {
                Text(message(problem))
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if recording && !compact {
                Text("Esc to cancel")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { if compact { start() } }
        .onDisappear(perform: stop)
    }

    private func message(_ problem: ShortcutStore.Problem) -> String {
        switch problem {
        case .needsModifier: return "Include ⌘, ⌥ or ⌃"
        case .usedBySystem: return "macOS already uses that one"
        case .usedByAnotherApp: return "Another app already uses that one"
        case .taken(let shortcut):
            return shortcut.isUsedBySystem ? "\(shortcut.display) is taken by macOS" : "\(shortcut.display) is taken by macOS or another app"
        case .tookFocus: return "That one is taken by macOS or another app"
        }
    }

    private func toggle() { recording ? stop() : start() }

    private func start() {
        problem = nil
        recording = true
        store.pause()
        keysDown = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            MainActor.assumeIsolated {
                if event.type == .keyUp {
                    // Shortcuts like ⇧⌘3 are swallowed before any app sees the key going down,
                    // but the key coming up still arrives: that's how a taken one is spotted.
                    if !keysDown.contains(event.keyCode) {
                        let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: event.modifierFlags.rawValue)
                        if shortcut.hasCommandLikeModifier { problem = .taken(shortcut) }
                    }
                    keysDown.remove(event.keyCode)
                    return
                }
                keysDown.insert(event.keyCode)
                if event.keyCode == UInt16(kVK_Escape) { stop(); onEnd?(); return }
                let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: event.modifierFlags.rawValue)
                problem = store.change(to: shortcut)
                if problem != .needsModifier { stop() }
                if problem == nil { onEnd?() }
            }
            return nil   // the keys go to the recorder, not the window
        }
        // Some combinations never reach the app at all, key-up included. Asking the keyboard which keys
        // are down still works (no permission needed): a key held with ⌘/⌥/⌃ that never sent a
        // key-down to the recorder has been taken by macOS or another app.
        var heldSince: [UInt16: Date] = [:]
        poll = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated {
                let flags = NSEvent.modifierFlags.intersection(Shortcut.relevant)
                for code in UInt16(0)..<UInt16(128) where !Shortcut.isModifierKey(code) {
                    let down = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code))
                    if !down { heldSince[code] = nil; continue }
                    if heldSince[code] == nil { heldSince[code] = .now }
                    guard !keysDown.contains(code), let since = heldSince[code], Date.now.timeIntervalSince(since) > 0.03 else { continue }
                    let shortcut = Shortcut(keyCode: UInt32(code), modifiers: flags.rawValue)
                    if shortcut.hasCommandLikeModifier, problem != .taken(shortcut) {
                        Logger.shortcut.info("taken (held, no key-down): \(shortcut.display, privacy: .public)")
                        problem = .taken(shortcut)
                    }
                }
            }
        }
        // Some taken shortcuts (⇧⌘4, ⇧⌘5, Spotlight…) pull focus away from Settings instead.
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                problem = .tookFocus
                stop()
            }
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        poll?.invalidate()
        poll = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        recording = false
        store.resume()
    }
}
