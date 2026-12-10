import SwiftUI
import AppKit

/// The welcome window: three short steps on first launch. What Copycrab does, letting it see the screen
/// (Screen Recording), and the shortcut with a card to try it on. It can be opened again from the menu or Settings.
@MainActor
enum Welcome {
    private static var window: NSWindow?
    private static var model: WelcomeModel?
    private static var delegate: WelcomeWindowDelegate?

    private static let seenKey = "welcomeSeen"
    /// Set while the person is off in System Settings: if Copycrab is restarted for the permission to take,
    /// the welcome opens again where they left off.
    private static let resumeKey = "welcomeResumeStep"

    /// The window's number while it's open, so the screen capture can include it (Copycrab's own windows are
    /// otherwise left out) and the try-it card can be pinched.
    static var windowNumber: Int? { window?.isVisible == true ? window?.windowNumber : nil }

    /// At launch: the first time ever, or coming back from a restart for the permission.
    static func showIfNeeded() {
        let defaults = UserDefaults.standard
        if let step = defaults.object(forKey: resumeKey) as? Int {
            show(step: step)
        } else if !defaults.bool(forKey: seenKey) {
            show(step: 0)
        }
    }

    static func show(step: Int = 0) {
        UserDefaults.standard.set(true, forKey: seenKey)
        UserDefaults.standard.removeObject(forKey: resumeKey)
        if let window, let model {
            model.step = step
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = WelcomeModel(step: step)
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 500),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Welcome to Copycrab"
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WelcomeView(model: model))
        let delegate = WelcomeWindowDelegate()
        self.delegate = delegate
        window.delegate = delegate
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        model.start()
    }

    static func close() { window?.performClose(nil) }

    /// The last step's button: the window closes and Crabby scuttles off to its home in the menu bar.
    static func finish() {
        guard let window else { return }
        // Where the big crab sits in the window (centred, near the top), in screen points.
        let start = CGPoint(x: window.frame.midX, y: window.frame.maxY - 44 - 46)
        window.performClose(nil)
        HomeWalk.run(from: start)
    }

    fileprivate static func didClose() {
        model?.stop()
        model = nil
        window = nil
        delegate = nil
        UserDefaults.standard.removeObject(forKey: resumeKey)
    }

    /// Called after every pinch: the try-it step celebrates (or nudges) if it's showing.
    static func noticePinch(_ text: String?, oneLine: Bool = false, secret: Bool = false) {
        guard let model, model.step == 2 else { return }
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
            // A trick only counts once the plain pinch has been done (its row isn't showing before that).
            if text != nil, model.pinched != nil {
                if oneLine { model.triedOneLine = true }
                if secret { model.triedSecret = true }
            }
            if text != nil || model.pinched == nil {
                model.pinched = text
                model.missed = text == nil
            }
        }
    }

    /// Off to System Settings: remember to come back to the permission step after a restart.
    fileprivate static func rememberPermissionStep() {
        UserDefaults.standard.set(1, forKey: resumeKey)
    }

    /// macOS only lets a running app see the screen after a restart once the permission is turned on.
    static func relaunch() {
        rememberPermissionStep()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

private final class WelcomeWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { Welcome.didClose() }
    }
}

@MainActor
final class WelcomeModel: ObservableObject {
    @Published var step: Int
    @Published var canSee = false
    /// The person has been sent to System Settings and we're waiting for the switch.
    @Published var waitingForSettings = false
    /// The text of the try-it pinch, once it's done.
    @Published var pinched: String?
    /// The try-it pinch found no text.
    @Published var missed = false
    /// The two tricks on the try-it step, ticked once tried.
    @Published var triedOneLine = false
    @Published var triedSecret = false

    private var timer: Timer?
    private var activeObserver: Any?
    /// For checking the look: --welcome-no-permission shows the steps as if Screen Recording were off.
    private let pretendNoPermission = CommandLine.arguments.contains("--welcome-no-permission")

    init(step: Int) {
        self.step = step
        check()
    }

    func start() {
        // Every second, and whenever Copycrab comes back to the front: has Screen Recording been turned on?
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activeObserver = nil
    }

    func check() {
        let now = !pretendNoPermission && CGPreflightScreenCaptureAccess()
        guard now != canSee else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.35)) {
            canSee = now
            if now { waitingForSettings = false }
        }
    }

    func openSystemSettings() {
        // The first time, this also puts Copycrab in the Screen Recording list.
        if !pretendNoPermission { CGRequestScreenCaptureAccess() }
        Welcome.rememberPermissionStep()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        withAnimation(.snappy) { waitingForSettings = true }
    }

    func go(to step: Int) {
        withAnimation(.snappy(duration: 0.3)) { self.step = step }
    }
}

// MARK: - The window

private let coral = Color(cgColor: CrabArt.coral)

struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch model.step {
                case 0: IntroStep().transition(.pageTurn)
                case 1: PermissionStep(model: model).transition(.pageTurn)
                default: TryItStep(model: model).transition(.pageTurn)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 44)
            .padding(.horizontal, 44)

            footer
        }
        .frame(width: 500, height: 500)
        .background(alignment: .top) {
            // A soft coral glow behind the crab, nothing more.
            RadialGradient(colors: [coral.opacity(0.16), coral.opacity(0)], center: .top, startRadius: 0, endRadius: 300)
                .frame(height: 300)
                .ignoresSafeArea()
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                ForEach(0..<3) { index in
                    Capsule()
                        .fill(index == model.step ? AnyShapeStyle(coral) : AnyShapeStyle(.quaternary))
                        .frame(width: index == model.step ? 18 : 7, height: 7)
                }
            }
            .animation(.snappy, value: model.step)
            .accessibilityElement()
            .accessibilityLabel("Step \(model.step + 1) of 3")
            Spacer()
            if model.step > 0 {
                Button("Back") { model.go(to: model.step - 1) }
                    .controlSize(.large)
            }
            primaryButton
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    @ViewBuilder private var primaryButton: some View {
        switch model.step {
        case 0:
            Button("Continue") { model.go(to: 1) }
                .welcomePrimary()
        case 1:
            if model.canSee {
                Button("Continue") { model.go(to: 2) }
                    .welcomePrimary()
            } else {
                Button("Skip for Now") { model.go(to: 2) }
                    .controlSize(.large)
            }
        default:
            Button(model.pinched == nil ? "Done" : "Start Pinching") { Welcome.finish() }
                .welcomePrimary()
        }
    }
}

private extension View {
    func welcomePrimary() -> some View {
        buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
    }
}

private extension AnyTransition {
    static var pageTurn: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24)))
    }
}

/// Crabby, big. Blinks now and then unless Reduce Motion is on.
private struct WelcomeCrab: View {
    var pose: CrabCursor.Pose
    var height: CGFloat = 92
    @State private var blinking = false

    var body: some View {
        var shown = pose
        if blinking, case .look = pose.eyes { shown.eyes = .blink }
        return Image(nsImage: CrabCursor.badge(shown, height: height))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            .accessibilityHidden(true)
            .task {
                guard !CrabCursor.reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Double.random(in: 2.5...5)))
                    blinking = true
                    try? await Task.sleep(for: .milliseconds(140))
                    blinking = false
                }
            }
    }
}

private struct StepHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Step 1: what it does

private struct IntroStep: View {
    var body: some View {
        VStack(spacing: 22) {
            WelcomeCrab(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 0, dy: 0), pawUp: true))
            StepHeader(title: "Meet Copycrab",
                       subtitle: "Pinch text off anything on your screen, with one shortcut.")
            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(symbol: "rectangle.dashed", title: "Drag a box over any text",
                           detail: "Pictures, videos, PDFs, screen shares, even pages that won’t let you select.")
                FeatureRow(symbol: "doc.on.clipboard", title: "It’s on your clipboard",
                           detail: "Paste it anywhere. Lists, tables and links come along neatly.")
                FeatureRow(symbol: "lock", title: "Stays on your Mac",
                           detail: "Text is read right here. Nothing is ever sent anywhere.")
            }
            .padding(.top, 6)
        }
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(coral)
                .frame(width: 26)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Step 2: Screen Recording

private struct PermissionStep: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        VStack(spacing: 22) {
            WelcomeCrab(pose: model.canSee
                        ? CrabCursor.Pose(clawOpen: true, eyes: .happy, pawUp: true, hop: true)
                        : CrabCursor.Pose(clawOpen: false, eyes: .sleepy, mouth: .flat))
            StepHeader(title: model.canSee ? "Crabby can see!" : "Let Crabby see your screen",
                       subtitle: model.canSee
                       ? "Screen Recording is on. Copycrab only looks inside the box you drag, and only when you pinch."
                       : "To read text, Copycrab needs the Screen Recording permission. It only looks inside the box you drag, and only when you pinch.")

            SettingsRowPicture(isOn: model.canSee)
                .padding(.top, 4)

            if model.canSee {
                Label("All set", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            } else if model.waitingForSettings {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for you to switch on Copycrab…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Text("Switched it on already? It may need a restart.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Button("Quit & Reopen") { Welcome.relaunch() }
                            .buttonStyle(.link)
                            .font(.system(size: 12, weight: .medium))
                    }
                }
                .transition(.opacity)
            } else {
                Button("Open System Settings") { model.openSystemSettings() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .transition(.opacity)
            }
        }
    }
}

/// A little picture of the row to look for in System Settings › Privacy & Security › Screen Recording.
private struct SettingsRowPicture: View {
    let isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("System Settings › Privacy & Security › Screen Recording")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.leading, 4)
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 24, height: 24)
                Text("Copycrab").font(.system(size: 13))
                Spacer()
                // A drawn switch (not a real one): this is a picture of where to click.
                Capsule()
                    .fill(isOn ? AnyShapeStyle(Color(nsColor: .systemBlue)) : AnyShapeStyle(.quaternary))
                    .frame(width: 32, height: 19)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                            .padding(2)
                    }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.background.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        }
        .frame(width: 300)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("In System Settings, Privacy and Security, Screen Recording: switch on Copycrab")
    }
}

// MARK: Step 3: the shortcut, and a go

private struct TryItStep: View {
    @ObservedObject var model: WelcomeModel
    @ObservedObject private var shortcut = ShortcutStore.shared
    @State private var changing = false

    private var done: Bool { model.pinched != nil }

    var body: some View {
        VStack(spacing: 20) {
            WelcomeCrab(pose: done
                        ? CrabCursor.Pose(clawOpen: false, eyes: .happy, extra: .scrap, hop: true)
                        : CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: 1)))
            StepHeader(title: done ? "You pinched it!" : "Give it a pinch",
                       subtitle: done
                       ? "It’s on your clipboard: paste it anywhere with ⌘V. Crabby waits in your menu bar whenever you need it."
                       : "Press your shortcut, then drag a box over the card below.")

            if done {
                // The shortcut has just been used: its place goes to the two tricks.
                TricksRow(triedOneLine: model.triedOneLine, triedSecret: model.triedSecret)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            } else if changing {
                ShortcutRecorder()
                    .frame(height: 44)
            } else {
                HStack(spacing: 5) {
                    ForEach(Array(keycaps.enumerated()), id: \.offset) { _, key in
                        Keycap(key)
                    }
                }
                .frame(height: 44)
                .accessibilityElement()
                .accessibilityLabel("Shortcut \(shortcut.current.display)")
            }
            if !done {
                Button(changing ? "Done Changing" : "Change Shortcut") {
                    withAnimation(.snappy) { changing.toggle() }
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                .padding(.top, -10)
            }

            TryCard(pinched: model.pinched, missed: model.missed)

            if !model.canSee {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Screen Recording is still off.")
                    Button("Turn it on") { model.go(to: 1) }.buttonStyle(.link)
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    /// "⇧⌘2" as separate keys: each modifier, then the key.
    private var keycaps: [String] {
        let s = shortcut.current
        var keys: [String] = []
        if s.flags.contains(.control) { keys.append("⌃") }
        if s.flags.contains(.option) { keys.append("⌥") }
        if s.flags.contains(.shift) { keys.append("⇧") }
        if s.flags.contains(.command) { keys.append("⌘") }
        return keys + [s.keyName]
    }
}

/// "Two tricks while you drag": Crabby with the one-liner pennant, and Ninja Crabby. Each ticks once tried on the card.
private struct TricksRow: View {
    let triedOneLine: Bool
    let triedSecret: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text("Two tricks while you drag")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), pennant: true),
                      key: "Hold ⇧", detail: "for one line", tried: triedOneLine)
                Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), ninja: true),
                      key: "Hold ⌥", detail: "in secret", tried: triedSecret)
            }
        }
    }

    private struct Trick: View {
        let pose: CrabCursor.Pose
        let key: String
        let detail: String
        let tried: Bool

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            HStack(spacing: 10) {
                Image(nsImage: CrabCursor.badge(pose, height: 34))
                    .frame(width: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text(key).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if tried {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: 196)
            .background(shape.fill(.background.opacity(0.7)))
            .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
            .accessibilityElement(children: .combine)
        }
    }
}

private struct Keycap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 19, weight: .medium, design: .rounded))
            .frame(minWidth: 40, minHeight: 40)
            .padding(.horizontal, label.count > 1 ? 8 : 0)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.background)
                    .shadow(color: .black.opacity(0.18), radius: 0, y: 1.5)
            )
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// Something to pinch: a short line of text on a card, with a dashed edge that says "drag over me".
private struct TryCard: View {
    let pinched: String?
    let missed: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 8) {
            Text("Crabs walk sideways, but your text goes straight to the clipboard.")
                .font(.system(size: 15, weight: .medium, design: .serif))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if pinched != nil {
                Label("Copied", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
                    .transition(.opacity)
            } else if missed {
                Text("No text in that box. Try dragging right over the words.")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(width: 340)
        .background(shape.fill(.background))
        .overlay(shape.strokeBorder(pinched != nil ? AnyShapeStyle(Color.green.opacity(0.6)) : AnyShapeStyle(coral.opacity(0.55)),
                                    style: StrokeStyle(lineWidth: 1.5, dash: pinched != nil ? [] : [5, 4])))
    }
}
