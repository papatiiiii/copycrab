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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 540),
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
        // Where the notice's crab sits in the picture, in screen points.
        let start = CGPoint(x: window.frame.midX, y: window.frame.maxY - 48 - 200)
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
private let stageSize = CGSize(width: 472, height: 240)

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
            .padding(.top, 40)

            footer
        }
        .frame(width: 520, height: 540)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Capsule()
                        .fill(index == model.step ? AnyShapeStyle(.primary.opacity(0.75)) : AnyShapeStyle(.primary.opacity(0.15)))
                        .frame(width: index == model.step ? 16 : 6, height: 6)
                }
            }
            .animation(.snappy, value: model.step)
            .accessibilityElement()
            .accessibilityLabel("Step \(model.step + 1) of 3")
            Spacer()
            secondaryButton
            primaryButton
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 22)
        .padding(.top, 12)
    }

    @ViewBuilder private var secondaryButton: some View {
        if model.step == 1 && !model.canSee {
            Button("Not Now") { model.go(to: 2) }
                .controlSize(.large)
        } else if model.step > 0 {
            Button("Back") { model.go(to: model.step - 1) }
                .controlSize(.large)
        }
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
                Button("Open System Settings") { model.openSystemSettings() }
                    .welcomePrimary()
            }
        default:
            Button("Done") { Welcome.finish() }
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
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 18)), removal: .opacity.combined(with: .offset(x: -18)))
    }
}

/// One step: a picture on a quiet stage, a title and a line under it, then whatever the step needs.
private struct StepLayout<Scene: View, Controls: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var scene: Scene
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(spacing: 0) {
            Stage { scene }
            VStack(spacing: 7) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .kerning(-0.2)
                    .contentTransition(.opacity)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 390)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            .padding(.top, 26)
            controls
                .padding(.top, 20)
        }
    }
}

/// The rounded panel the pictures sit on: a faint dot grid, like a design canvas.
private struct Stage<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(.primary.opacity(colorScheme == .dark ? 0.05 : 0.035))
            Canvas { context, size in
                let dot = Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.11)
                var y: CGFloat = 8
                while y < size.height {
                    var x: CGFloat = 8
                    while x < size.width {
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)), with: .color(dot))
                        x += 16
                    }
                    y += 16
                }
            }
            content
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.07), lineWidth: 0.5))
    }
}

/// A little app window for the pictures: three quiet dots and a white page.
private struct MiniWindow<Content: View>: View {
    let size: CGSize
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<3) { _ in Circle().fill(.primary.opacity(0.13)).frame(width: 7, height: 7) }
            }
            .padding(.leading, 10)
            .frame(height: 22)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height)
        .background(shape.fill(Color(nsColor: .textBackgroundColor)))
        .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
        .shadow(color: .black.opacity(0.05), radius: 1, y: 0.5)
    }
}

/// Crabby at cursor size (where it's cutest), a touch enlarged. Placed by the tip of its claw, like the real cursor.
private struct CursorCrab: View {
    let pose: CrabCursor.Pose
    /// Where the claw tip points, in the parent's coordinates.
    let tip: CGPoint
    var scale: CGFloat = 1.35

    var body: some View {
        let image = CrabCursor.image(pose)
        let aim = CGPoint(x: (CrabArt.aim.x / 2 + CrabArt.paddingPoints) * scale, y: (CrabArt.aim.y / 2 + CrabArt.paddingPoints) * scale)
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .offset(x: tip.x - aim.x, y: tip.y - aim.y)
            .accessibilityHidden(true)
    }
}

/// The notice as it looks after a pinch, small, for the pictures.
private struct MiniNotice: View {
    let message: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 7) {
            Image(nsImage: CrabCursor.badge(CrabCursor.Pose(clawOpen: false, eyes: .happy), height: 22))
            Text(message)
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(.leading, 8)
        .padding(.trailing, 13)
        .padding(.vertical, 7)
        .background(shape.fill(.regularMaterial))
        .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
private func ease(_ x: Double) -> Double { let t = clamp(x); return t * t * (3 - 2 * t) }
private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

// MARK: Step 1: what it does

private struct IntroStep: View {
    var body: some View {
        StepLayout(title: "Pinch text from anywhere",
                   subtitle: "Drag over any text on your screen, even in pictures and videos,\nand it lands on your clipboard.") {
            IntroScene()
        } controls: {
            HStack(spacing: 18) {
                Fact(symbol: "lock", text: "Stays on your Mac")
                Fact(symbol: "list.bullet", text: "Keeps lists and tables")
                Fact(symbol: "link", text: "Spots links and dates")
            }
        }
    }

    private struct Fact: View {
        let symbol: String
        let text: String
        var body: some View {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(coral)
                Text(text).foregroundStyle(.secondary)
            }
            .font(.system(size: 11.5, weight: .medium))
        }
    }
}

/// A little film of a pinch: Crabby drags a box over some text, lets go, and the notice pops up. On a loop.
private struct IntroScene: View {
    private let cycle = 5.8
    private let windowOrigin = CGPoint(x: 76, y: 26)
    private let windowSize = CGSize(width: 320, height: 150)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: CrabCursor.reduceMotion)) { context in
            let t = CrabCursor.reduceMotion ? 3.2 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
            frame(at: t)
        }
    }

    private func frame(at t: Double) -> some View {
        let start = CGPoint(x: windowOrigin.x + 12, y: windowOrigin.y + 31)
        let end = CGPoint(x: windowOrigin.x + windowSize.width - 14, y: windowOrigin.y + 124)
        // Crabby waits beside the window, scuttles to the first word, drags, lets go, then heads back.
        let away = CGPoint(x: windowOrigin.x - 44, y: windowOrigin.y + 70)
        let approach = ease((t - 0.4) / 0.6)
        let drag = ease((t - 1.1) / 1.3)
        let back = ease((t - 4.6) / 0.9)
        let released = t >= 2.5 && t < 4.6
        let fade = 1 - clamp((t - 4.3) / 0.4)
        let notice = ease((t - 2.6) / 0.35) * fade
        let corner = lerp(start, end, drag)
        let tip = t < 1.1 ? lerp(away, start, approach) : lerp(corner, away, back)
        let moving = (t > 0.4 && t < 1.0) || (t > 1.1 && t < 2.4) || (t > 4.6 && t < 5.5)
        let step = moving ? (Int(t * 10) % 2 == 0 ? 1 : 2) : 0
        var pose = CrabCursor.Pose(clawOpen: !released, eyes: released ? .happy : t > 4.6 ? .look(dx: -1, dy: 0) : .look(dx: 1, dy: 1))
        pose.step = step

        return ZStack(alignment: .topLeading) {
            MiniWindow(size: windowSize) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Saturday Market")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Forty stalls of local produce, fresh bread and flowers. Every week from 8 am to 2 pm on Brewery Lane.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.75))
                        .lineSpacing(3)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
            }
            .offset(x: windowOrigin.x, y: windowOrigin.y)

            // The selection: a soft grey box with a white edge, as in the real thing.
            if t > 1.1 && t < 4.7 {
                let rect = CGRect(x: min(start.x, corner.x), y: min(start.y, corner.y),
                                  width: abs(corner.x - start.x), height: abs(corner.y - start.y))
                Rectangle()
                    .fill(Color(white: 0.55, opacity: 0.28))
                    .overlay(Rectangle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .opacity(fade)
            }

            CursorCrab(pose: pose, tip: tip)

            MiniNotice(message: "Pinched 22 words")
                .frame(width: stageSize.width)
                .offset(y: 190 + (1 - notice) * 8)
                .opacity(notice)
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }
}

// MARK: Step 2: Screen Recording

private struct PermissionStep: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        StepLayout(title: model.canSee ? "Copycrab can see" : "Let Copycrab see your screen",
                   subtitle: model.canSee
                   ? "Thanks! It only ever looks inside the box you drag,\nand nothing ever leaves your Mac."
                   : "Switch on Copycrab under Screen Recording.\nIt only ever looks inside the box you drag.") {
            PermissionScene(isOn: model.canSee)
        } controls: {
            Group {
                if model.canSee {
                    Label("Screen Recording is on", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 12, weight: .medium))
                } else if model.waitingForSettings {
                    VStack(spacing: 6) {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.mini)
                            Text("Waiting for the switch…").foregroundStyle(.secondary)
                        }
                        HStack(spacing: 3) {
                            Text("Switched it on? macOS may need Copycrab to restart.").foregroundStyle(.tertiary)
                            Button("Quit & Reopen") { Welcome.relaunch() }
                                .buttonStyle(.link)
                        }
                    }
                    .font(.system(size: 11.5))
                } else {
                    Text("System Settings › Privacy & Security › Screen Recording")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .transition(.opacity)
        }
    }
}

/// A small System Settings window with the Copycrab switch, and Crabby below it looking up at the switch.
private struct PermissionScene: View {
    let isOn: Bool
    @State private var pulse = false

    private let origin = CGPoint(x: 56, y: 24)
    private let size = CGSize(width: 360, height: 168)

    var body: some View {
        ZStack(alignment: .topLeading) {
            MiniWindow(size: size) {
                HStack(spacing: 0) {
                    // Sidebar: a few blank rows, the Privacy one picked.
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(0..<5) { row in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2.5).fill(row == 3 ? Color.white.opacity(0.9) : Color.primary.opacity(0.15))
                                    .frame(width: 10, height: 10)
                                Capsule().fill(row == 3 ? Color.white.opacity(0.8) : Color.primary.opacity(0.1))
                                    .frame(width: [44, 36, 50, 40, 32][row], height: 5)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5).fill(row == 3 ? Color.accentColor : .clear))
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.top, 4)
                    .frame(width: 100, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Color.primary.opacity(0.03))

                    VStack(alignment: .leading, spacing: 9) {
                        Text("Screen Recording")
                            .font(.system(size: 11.5, weight: .semibold))
                        VStack(spacing: 0) {
                            row(icon: AnyView(Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 18, height: 18)),
                                name: AnyView(Text("Copycrab").font(.system(size: 11))), on: isOn, highlight: !isOn)
                            Divider().padding(.leading, 34)
                            row(icon: AnyView(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.12)).frame(width: 18, height: 18)),
                                name: AnyView(Capsule().fill(Color.primary.opacity(0.1)).frame(width: 46, height: 5)), on: false, highlight: false)
                                .opacity(0.7)
                        }
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.035)))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                }
            }
            .offset(x: origin.x, y: origin.y)

            // Crabby, just below the window, looking up at the switch (and cheering once it's on).
            CursorCrab(pose: isOn ? CrabCursor.Pose(clawOpen: true, eyes: .happy, pawUp: true, hop: true)
                                  : CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 0, dy: -1), mouth: .flat, sitting: true),
                       tip: CGPoint(x: 362, y: 198), scale: 1.45)
                .animation(.spring(duration: 0.4, bounce: 0.5), value: isOn)
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }

    private func row(icon: AnyView, name: AnyView, on: Bool, highlight: Bool) -> some View {
        HStack(spacing: 8) {
            icon
            name
            Spacer()
            Capsule()
                .fill(on ? AnyShapeStyle(Color(nsColor: .systemBlue)) : AnyShapeStyle(Color.primary.opacity(0.12)))
                .frame(width: 26, height: 15)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5).padding(1.5)
                }
                .background {
                    // A soft coral ring pulsing round the switch to press.
                    if highlight {
                        Capsule().strokeBorder(coral.opacity(pulse ? 0.15 : 0.6), lineWidth: 2)
                            .padding(-4)
                            .onAppear {
                                guard !CrabCursor.reduceMotion else { return }
                                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
                            }
                    }
                }
                .animation(.spring(duration: 0.35, bounce: 0.3), value: on)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }
}

// MARK: Step 3: the shortcut, and a go

private struct TryItStep: View {
    @ObservedObject var model: WelcomeModel
    @ObservedObject private var shortcut = ShortcutStore.shared
    @State private var changing = false

    private var done: Bool { model.pinched != nil }

    var body: some View {
        StepLayout(title: done ? "Nicely pinched" : "Try your first pinch",
                   subtitle: done
                   ? "It’s on your clipboard, ready to paste anywhere with ⌘V.\nTwo more tricks for later:"
                   : "Press \(shortcut.current.display), then drag over the card above.") {
            TryScene(words: model.pinched.map { $0.split(whereSeparator: \.isWhitespace).count }, missed: model.missed)
        } controls: {
            if done {
                HStack(spacing: 10) {
                    Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), pennant: true),
                          title: "One-liner", detail: "Hold ⇧ while dragging", tried: model.triedOneLine)
                    Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), ninja: true),
                          title: "Secret pinch", detail: "Hold ⌥ · not saved", tried: model.triedSecret)
                }
                .transition(.opacity)
            } else {
                VStack(spacing: 9) {
                    if changing {
                        ShortcutRecorder().frame(height: 34)
                    } else {
                        HStack(spacing: 4) {
                            ForEach(Array(keycaps.enumerated()), id: \.offset) { _, key in Keycap(key) }
                        }
                        .frame(height: 34)
                        .accessibilityElement()
                        .accessibilityLabel("Shortcut \(shortcut.current.display)")
                    }
                    HStack(spacing: 10) {
                        Button(changing ? "Done" : "Change Shortcut") { withAnimation(.snappy) { changing.toggle() } }
                            .buttonStyle(.link)
                        if !model.canSee {
                            Text("·").foregroundStyle(.tertiary)
                            Button("Screen Recording is off") { model.go(to: 1) }
                                .buttonStyle(.link)
                                .tint(.orange)
                        }
                    }
                    .font(.system(size: 11.5))
                }
                .transition(.opacity)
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

    private struct Trick: View {
        let pose: CrabCursor.Pose
        let title: String
        let detail: String
        let tried: Bool

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            HStack(spacing: 9) {
                Image(nsImage: CrabCursor.image(pose))
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if tried {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .frame(width: 200)
            .background(shape.fill(.primary.opacity(0.04)))
            .accessibilityElement(children: .combine)
        }
    }
}

private struct Keycap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Text(label)
            .font(.system(size: 14, weight: .medium))
            .frame(minWidth: 30, minHeight: 30)
            .padding(.horizontal, label.count > 1 ? 7 : 0)
            .background(shape.fill(Color(nsColor: .textBackgroundColor)).shadow(color: .black.opacity(0.14), radius: 0, y: 1))
            .overlay(shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
    }
}

/// The card to pinch, with Crabby waiting by its corner. After the pinch, the notice shows below it.
private struct TryScene: View {
    /// Words in the pinch, once it's done.
    let words: Int?
    let missed: Bool
    @State private var bob = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 8) {
                Text("TRY ME")
                    .font(.system(size: 9.5, weight: .bold))
                    .kerning(1)
                    .foregroundStyle(coral)
                Text("Crabs walk sideways, but your text goes straight to the clipboard.")
                    .font(.system(size: 15, weight: .medium))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(width: 320, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
            .shadow(color: .black.opacity(0.05), radius: 1, y: 0.5)
            .offset(x: 76, y: 46)

            if let words {
                MiniNotice(message: words == 1 ? "Pinched 1 word" : "Pinched \(words) words")
                    .frame(width: stageSize.width)
                    .offset(y: 178)
                    .transition(.offset(y: 8).combined(with: .opacity))
            } else {
                // Crabby by the card's top-left corner, ready to drag, bobbing a little.
                CursorCrab(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: 1)), tip: CGPoint(x: 30, y: bob ? 92 : 94), scale: 1.45)
                    .transition(.opacity)
                    .onAppear {
                        guard !CrabCursor.reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { bob = true }
                    }
                if missed {
                    Text("No text in that box. Drag right over the words.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                        .frame(width: stageSize.width)
                        .offset(y: 196)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }
}
