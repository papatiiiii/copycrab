import SwiftUI
import AppKit
import AVFoundation
import CoreImage
import ImageIO
import ServiceManagement

/// The welcome window: three short steps on first launch. What Copycrab does, letting it see the screen
/// (Screen Recording), and the shortcut with a card to try it on. It can be opened again from the menu or Settings.
@MainActor
enum Welcome {
    private static var window: NSWindow?
    private static var model: WelcomeModel?
    private static var delegate: WelcomeWindowDelegate?
    /// Set once Copycrab starts quitting: the window closes then too, and that's no goodbye.
    private static var quitting = false
    private static var quitObserver: Any?
    /// Watching for the moment Copycrab can come to the front after a restart (see bringToFrontAfterRestart).
    private static var frontObservers: [(NotificationCenter, Any)] = []

    private static let seenKey = "welcomeSeen"
    /// Set while the person is off in System Settings: if Copycrab is restarted for the permission to take,
    /// the welcome opens again where they left off.
    private static let resumeKey = "welcomeResumeStep"
    /// Set from the first launch until the welcome is finished (Done, or closed once Copycrab can see the screen).
    /// Belt and braces for the resume note: however Copycrab gets restarted, once Screen Recording is on the
    /// welcome comes back at "You're all set". Never set for people who finished the welcome before it existed.
    private static let unfinishedKey = "welcomeUnfinished"

    /// The window's number while it's open, so the screen capture can include it (Copycrab's own windows are
    /// otherwise left out) and the try-it card can be pinched.
    static var windowNumber: Int? { window?.isVisible == true ? window?.windowNumber : nil }

    /// At launch: the first time ever, or coming back from a restart for the permission.
    static func showIfNeeded() {
        let defaults = UserDefaults.standard
        if let step = defaults.object(forKey: resumeKey) as? Int {
            show(step: step, afterRestart: true)
        } else if !defaults.bool(forKey: seenKey) {
            defaults.set(true, forKey: unfinishedKey)
            show(step: 0)
        } else if defaults.bool(forKey: unfinishedKey), CGPreflightScreenCaptureAccess() {
            // Started, never finished, and Copycrab can see the screen now: on to "You're all set".
            show(step: 1, afterRestart: true)
        }
    }

    /// `afterRestart`: Copycrab was just relaunched (by macOS's "Quit & Reopen" after the Screen Recording
    /// switch, as a rule), so it starts in the background with System Settings still in front.
    static func show(step: Int = 0, afterRestart: Bool = false) {
        UserDefaults.standard.set(true, forKey: seenKey)
        UserDefaults.standard.removeObject(forKey: resumeKey)
        watchForQuit()
        if let window, let model {
            model.step = step
            bringToFront(window)
            return
        }
        let model = WelcomeModel(step: step)
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 476),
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
        bringToFront(window)
        if afterRestart { bringToFrontAfterRestart(window) }
        // Back after the restart for the permission, and it's on: that's worth a pinch of confetti.
        if afterRestart, step == 1, model.canSee { model.confettiAt = .now }
        model.start()
    }

    /// Quitting closes every window, and didClose would take that for the person closing the welcome
    /// (and forget where they were). So note when Copycrab starts quitting: that comes first.
    private static func watchForQuit() {
        guard quitObserver == nil else { return }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { quitting = true }
        }
    }

    static func close() { window?.performClose(nil) }

    /// For checking the look: --welcome 2 --welcome-confetti throws the "You're all set" confetti once the window's up.
    static func throwConfetti() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { model?.confettiAt = .now }
    }

    /// A menu bar app isn't the active app, and macOS's polite activation is easily ignored (above all
    /// while the menu that was clicked is still closing). So: wait for the menu to go, then insist.
    private static func bringToFront(_ window: NSWindow) {
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            NSApp.activate()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }

    /// After a restart macOS turns down Copycrab's activation (it was launched in the background, and System
    /// Settings is still the app in front), so the window would open behind System Settings and go unseen.
    /// So it floats above everything until Copycrab is the active app, and asks to come forward again whenever
    /// System Settings lets go of the front (the person switching away from it, or closing it).
    private static func bringToFrontAfterRestart(_ window: NSWindow) {
        window.level = .floating
        let done = {
            window.level = .normal
            for (center, observer) in frontObservers { center.removeObserver(observer) }
            frontObservers = []
        }
        let app = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                done()
                window.makeKeyAndOrderFront(nil)
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let settings = workspace.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { note in
            let gone = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard gone?.bundleIdentifier == "com.apple.systempreferences" else { return }
            MainActor.assumeIsolated {
                NSApp.activate()
                window.orderFrontRegardless()
            }
        }
        frontObservers = [(NotificationCenter.default, app), (workspace, settings)]
        // And ask once the launch has settled: macOS sometimes says yes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NSApp.activate()
            window.orderFrontRegardless()
        }
    }

    /// The last step's button: the window closes and Crabby scuttles off to its home in the menu bar.
    static func finish() {
        guard let window else { return }
        // The ticked-by-default "Open at login" box on the last step.
        if let model, model.offeredLogin, model.openAtLogin, SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }
        UserDefaults.standard.removeObject(forKey: unfinishedKey)
        // The middle of the picture, in screen points.
        let start = CGPoint(x: window.frame.midX, y: window.frame.maxY - 36 - 115)
        window.performClose(nil)
        HomeWalk.run(from: start)
    }

    fileprivate static func didClose() {
        let couldSee = model?.canSee == true
        model?.stop()
        model = nil
        window = nil
        delegate = nil
        for (center, observer) in frontObservers { center.removeObserver(observer) }
        frontObservers = []
        // Closed by quitting (macOS's "Quit & Reopen" after the Screen Recording switch, or relaunch()):
        // keep the notes, so the next launch picks up where the person was.
        guard !quitting else { return }
        UserDefaults.standard.removeObject(forKey: resumeKey)
        // Closed by the person once Copycrab can see the screen: they're through, don't bring it back.
        if couldSee { UserDefaults.standard.removeObject(forKey: unfinishedKey) }
    }

    /// Called when the shortcut starts a pinch: the try-it step stops showing how, and lights up its keys.
    static func noticeShortcut() {
        guard let model else { return }
        model.pressedShortcut = true
        model.shortcutAt = .now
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
        UserDefaults.standard.set(true, forKey: unfinishedKey)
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
    /// "Open at login" on the "You're all set" step: ticked unless turned off; applied when Done is pressed.
    @Published var openAtLogin = true
    /// Only a box the person has actually seen counts: skipping the permission step skips the login item too.
    var offeredLogin = false
    /// The two tricks on the try-it step, ticked once tried.
    @Published var triedOneLine = false
    @Published var triedSecret = false
    /// When Crabby threw its pinch of confetti for "You're all set": the moment Screen Recording came on with the
    /// window open, or the welcome coming back after the restart for it. Not for Back, or opening it from the menu.
    @Published var confettiAt: Date?
    private var ready = false
    /// The shortcut has been pressed with the welcome open: the try-it step's demo has done its job.
    @Published var pressedShortcut = false
    /// When the shortcut last went off, so its keycaps can all press down together.
    @Published var shortcutAt: Date?

    private var timer: Timer?
    private var activeObserver: Any?
    /// For checking the look: --welcome-no-permission shows the steps as if Screen Recording were off.
    private let pretendNoPermission = CommandLine.arguments.contains("--welcome-no-permission")

    init(step: Int) {
        self.step = step
        check()
        ready = true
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
        if now && ready { confettiAt = .now }
    }

    func openSystemSettings() {
        Welcome.rememberPermissionStep()
        // The first time, macOS's own notice shows instead, with its own button to the page.
        ScreenAccess.openSettings()
        withAnimation(.snappy) { waitingForSettings = true }
    }

    func go(to step: Int) {
        withAnimation(.snappy(duration: 0.3)) { self.step = step }
    }
}

// MARK: - The window

private let coral = Color(cgColor: CrabArt.coral)
private let stageSize = CGSize(width: 472, height: 230)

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
            .padding(.top, 36)

            footer
        }
        .frame(width: 520, height: 476)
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
            if model.step == 1 && !model.canSee {
                Button("Skip") { model.go(to: 2) }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 6)
            }
            Spacer()
            secondaryButton
            primaryButton
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .padding(.top, 8)
    }

    @ViewBuilder private var secondaryButton: some View {
        if model.step > 0 {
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
            // Until the first pinch, the way out is a quiet Skip: the step's real button is the shortcut.
            if model.pinched == nil {
                Button("Skip") { Welcome.finish() }
                    .controlSize(.large)
            } else {
                Button("Done") { Welcome.finish() }
                    .welcomePrimary()
            }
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
    var stageHeight: CGFloat = stageSize.height
    @ViewBuilder var scene: Scene
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(spacing: 0) {
            Stage(height: stageHeight) { scene }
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
                    .frame(maxWidth: 450)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            .padding(.top, 22)
            controls
                .padding(.top, 16)
        }
    }
}

/// The rounded panel the pictures sit on: a faint dot grid, like a design canvas.
private struct Stage<Content: View>: View {
    var height: CGFloat = stageSize.height
    /// Off only for the README GIF, where the fine dots turn to mush.
    var dots = true
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(.primary.opacity(colorScheme == .dark ? 0.05 : 0.035))
            if dots {
                Canvas { context, size in
                    let dot = Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.11)
                    // Centred, so the margin around the dots is the same on every side.
                    let x0 = 8 + size.width.truncatingRemainder(dividingBy: 16) / 2
                    var y = 8 + size.height.truncatingRemainder(dividingBy: 16) / 2
                    while y < size.height - 4 {
                        var x = x0
                        while x < size.width - 4 {
                            context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)), with: .color(dot))
                            x += 16
                        }
                        y += 16
                    }
                }
            }
            content
        }
        .frame(width: stageSize.width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.07), lineWidth: 0.5))
    }
}

/// A little app window for the pictures: three quiet dots and a white page.
private struct MiniWindow<Content: View>: View {
    let size: CGSize
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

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
        .background(Color(nsColor: .textBackgroundColor))
        // Clipped, so the sidebar's tint follows the rounded corners instead of poking out square.
        .clipShape(shape)
        // In dark mode the window's own darker fill already sets it apart; a light line there only traced
        // the lighter sidebar. In light mode a faint edge keeps the white window off the pale stage.
        .overlay(shape.strokeBorder(.primary.opacity(colorScheme == .dark ? 0 : 0.06), lineWidth: 1))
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
    var tip: String? = nil
    var action: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 7) {
            Image(nsImage: CrabCursor.badge(CrabCursor.Pose(clawOpen: false, eyes: .happy), height: 22))
            VStack(alignment: .leading, spacing: 0) {
                Text(message).font(.system(size: 12, weight: .semibold))
                if let tip { Text(tip).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            if let action {
                Text(action)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.primary.opacity(0.1)))
                    .padding(.leading, 4)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, action == nil ? 13 : 7)
        .padding(.vertical, 7)
        .background(shape.fill(colorScheme == .dark ? Color(white: 0.25) : .white))
        .overlay(shape.strokeBorder(.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), lineWidth: 1))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.10), radius: 10, y: 4)
    }
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
private func ease(_ x: Double) -> Double { let t = clamp(x); return t * t * (3 - 2 * t) }
private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

// MARK: Step 1: welcome, and what it can do

private struct IntroStep: View {
    var body: some View {
        StepLayout(title: "Meet your new shortcut",
                   subtitle: "Pinch any text from your screen, paste it anywhere.\nCrabby knows what it caught.") {
            IntroScene()
        } controls: {
            Label("Super private: nothing ever leaves your Mac.", systemImage: "lock.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .labelStyle(QuietLabel())
        }
    }
}

private struct QuietLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 10.5, weight: .semibold))
            configuration.title
        }
    }
}

/// One pinch in the welcome film: the thing on screen, where Crabby drags (in stage points), and what the notice says.
private struct Example {
    /// The thing, at this many seconds into its turn (only the beach video changes with time).
    let object: (_ local: Double) -> AnyView
    let origin: CGPoint
    let from: CGPoint
    let to: CGPoint
    let message: String
    var tip: String? = nil
    var action: String? = nil
    /// How Crabby takes this catch, once the box is let go.
    var reaction: Reaction = .proud
}

private enum Reaction { case proud, dance, whoa, nod, read }

/// The welcome film: Crabby says hi, then pinches a link off a shared screen in a video call, the location tag
/// off a playing beach video, a date on a poster, some code, a QR code and, last, a table, each with the notice it
/// really gets. On a loop.
private struct IntroScene: View {
    @State private var appeared = Date.now
    private let hello = 1.8
    private let each = 3.4
    /// For checking the look: --welcome-film N holds the film on example N (1 to 6), selection drawn and notice up.
    private static let frozenAt: Double? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--welcome-film"), i + 1 < args.count, let n = Double(args[i + 1]) else { return nil }
        return 1.8 + (n - 1) * 3.4 + 2.5
    }()

    /// Every object is centred on the stage and sits on the same line, so the film doesn't jump about.
    private static func at(_ size: CGSize) -> CGPoint { CGPoint(x: (stageSize.width - size.width) / 2, y: 152 - size.height) }

    /// The flyer's date, written the way the real notice writes it (in your own language and clock).
    private static let partyTime: String = {
        let date = DateComponents(calendar: .current, year: 2031, month: 6, day: 14, hour: 21).date ?? .now
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }()

    private var examples: [Example] {
        [
            Example(object: { _ in AnyView(VideoCall()) }, origin: Self.at(VideoCall.size), from: CGPoint(x: 17, y: 94), to: CGPoint(x: 136, y: 112),
                    message: "Pinched a link", tip: "example.com", action: "Open", reaction: .whoa),
            Example(object: { AnyView(BeachVideo(time: $0)) }, origin: Self.at(BeachVideo.size),
                    // Bottom-left to top-right: Crabby ends at the title's top-right corner and hangs off the window's
                    // edge, clear of the title and the progress bar.
                    from: CGPoint(x: BeachVideo.tagBox.minX, y: BeachVideo.tagBox.maxY),
                    to: CGPoint(x: BeachVideo.tagBox.maxX, y: BeachVideo.tagBox.minY),
                    message: "Caught a place", tip: BeachVideo.place, action: "Open in Maps", reaction: .read),
            Example(object: { _ in AnyView(Poster()) }, origin: Self.at(Poster.size), from: CGPoint(x: 23, y: 53), to: CGPoint(x: 86, y: 65),
                    message: "Caught a date", tip: Self.partyTime, action: "Add to Calendar", reaction: .dance),
            Example(object: { _ in AnyView(CodeEditor()) }, origin: Self.at(CodeEditor.size), from: CGPoint(x: 30, y: 30), to: CGPoint(x: 260, y: 104),
                    message: "Pinched a snippet", tip: "4 lines of Swift", reaction: .nod),
            Example(object: { _ in AnyView(TidePoster()) }, origin: Self.at(TidePoster.size), from: CGPoint(x: 8, y: 8), to: CGPoint(x: 104, y: 104),
                    message: "Caught a QR code", tip: "example.com", action: "Open", reaction: .whoa),
            Example(object: { _ in AnyView(Sheet()) }, origin: Self.at(Sheet.size), from: CGPoint(x: 16, y: 14), to: CGPoint(x: 266, y: 118),
                    message: "Pinched a table", tip: "3 × 4", action: "As text", reaction: .proud),
        ]
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: CrabCursor.reduceMotion)) { context in
            let elapsed = Self.frozenAt ?? (CrabCursor.reduceMotion ? hello + 2.4 : context.date.timeIntervalSince(appeared))
            frame(at: elapsed)
        }
        .onAppear { appeared = .now }
        .task { await BeachVideo.Frames.shared.load() }
        .onDisappear { BeachVideo.Frames.shared.drop() }
    }

    private func frame(at elapsed: Double) -> some View {
        let examples = examples
        let greeting = CGPoint(x: 214, y: 86)
        if elapsed < hello {
            let wave = Int(elapsed / 0.3) % 2 == 0
            // The first object starts to arrive while Crabby settles down to cursor size and glances at it,
            // so there's no beat of empty stage between the hello and the first pinch.
            let first = examples[0]
            let arriving = Self.arrival(elapsed - hello)
            return AnyView(ZStack(alignment: .topLeading) {
                let settle = ease((elapsed - (hello - 0.25)) / 0.25)
                if arriving > 0 {
                    first.object(0)
                        .offset(x: first.origin.x, y: first.origin.y + (1 - arriving) * 6)
                        .opacity(arriving)
                        .scaleEffect(0.97 + 0.03 * arriving)
                }
                CursorCrab(pose: CrabCursor.Pose(clawOpen: true, eyes: settle > 0.5 ? .look(dx: -1, dy: -1) : .happy,
                                                 pawUp: wave && settle == 0, extra: settle > 0.3 ? .none : .hi),
                           tip: greeting, scale: 1.7)
                    .opacity(ease(elapsed / 0.3))
            }
            .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
        }
        let t = elapsed - hello
        let index = Int(t / each) % examples.count
        let local = t.truncatingRemainder(dividingBy: each)
        let example = examples[index]
        let before = examples[(index + examples.count - 1) % examples.count]
        let previousEnd = t < each ? greeting : point(before.to, in: before)

        let first = t < each
        let shown = (first ? Self.arrival(local) : ease(local / 0.3)) * (1 - ease((local - 3.05) / 0.35))
        // From the hello, Crabby glides straight to the first corner, shrinking to cursor size on the way.
        let approach = first ? ease(local / 0.7) : ease((local - 0.1) / 0.5)
        let drag = ease((local - 0.7) / 0.8)
        let released = local >= 1.6
        let notice = ease((local - 1.7) / 0.3) * (1 - ease((local - 2.95) / 0.3))
        let start = point(example.from, in: example), end = point(example.to, in: example)
        let corner = lerp(start, end, drag)
        let tip = local < 0.7 ? lerp(previousEnd, start, approach) : corner
        let moving = (!first && local > 0.1 && local < 0.6) || (local > 0.7 && local < 1.5)
        // While dragging, the claw snips open and shut every 14 pt, like the real cursor.
        let dragged = hypot(corner.x - start.x, corner.y - start.y)
        let snipping = local >= 0.7 && !released
        var pose = CrabCursor.Pose(clawOpen: snipping ? Int(dragged / 14) % 2 == 0 : !released,
                                   eyes: local < 0.7 ? .look(dx: -1, dy: -1) : .look(dx: 1, dy: 1))
        pose.step = moving ? (Int(local * 10) % 2 == 0 ? 1 : 2) : 0
        if released { react(&pose, example.reaction, since: local - 1.6) }

        return AnyView(ZStack(alignment: .topLeading) {
            example.object(local)
                .offset(x: example.origin.x, y: example.origin.y)
                .opacity(shown)
                .scaleEffect(0.97 + 0.03 * shown)
                .offset(y: first ? (1 - min(shown, 1)) * 6 : 0)

            if local > 0.7 && local < 3.1 {
                let rect = CGRect(x: min(start.x, corner.x), y: min(start.y, corner.y),
                                  width: abs(corner.x - start.x), height: abs(corner.y - start.y))
                Rectangle()
                    .fill(Color(white: 0.55, opacity: 0.28))
                    .overlay(Rectangle().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .opacity(1 - ease((local - 2.75) / 0.3))
            }

            MiniNotice(message: example.message, tip: example.tip, action: example.action)
                .frame(width: stageSize.width)
                .offset(y: 168 + (1 - notice) * 8)
                .opacity(notice)

            CursorCrab(pose: pose, tip: tip, scale: first && local < 0.7 ? 1.7 - 0.35 * approach : 1.35)
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
    }

    /// Each catch gets its own little response: proud of a table, a dance for a party, a "whoa" at a link,
    /// a knowing nod at code, and a careful read of a sign.
    private func react(_ pose: inout CrabCursor.Pose, _ reaction: Reaction, since t: Double) {
        pose.clawOpen = false
        pose.eyes = .happy
        switch reaction {
        case .proud:
            break
        case .dance:
            pose.lean = t < 1.2 ? (Int(t / 0.45) % 2 == 0 ? -1 : 1) : 0
            if t < 1.2 { pose.mouth = .open }
        case .whoa:
            if t < 0.5 { pose.eyes = .wide; pose.mouth = .open }
        case .nod:
            pose.mouth = .flat
            if t > 0.2 && t < 0.45 { pose.eyes = .look(dx: 0, dy: 1) }
        case .read:
            if t < 0.6 { pose.eyes = .look(dx: -1, dy: -1); pose.lean = -1; pose.mouth = .flat } else if t < 1.0 { pose.mouth = .open }
        }
    }

    /// How far the first object has faded in, from 0.6 s before the hello ends (t is time since it ended).
    private static func arrival(_ t: Double) -> Double { ease((t + 0.6) / 0.9) }

    private func point(_ p: CGPoint, in example: Example) -> CGPoint {
        CGPoint(x: example.origin.x + p.x, y: example.origin.y + p.y)
    }
}

// MARK: The things Crabby pinches in the film

/// Shared look for the film's objects: one corner radius, one soft shadow.
private extension View {
    func objectShadow() -> some View {
        shadow(color: .black.opacity(0.10), radius: 12, y: 6)
            .shadow(color: .black.opacity(0.06), radius: 1, y: 0.5)
    }
}

/// A short video playing: waves at dusk (Thomas's own clip, filmed in Duinbergen), tagged with where it was shot
/// the way a travel vlog does it. Crabby pinches the tag and gets Maps. It sits in a player window exactly the size
/// of the video call's, with the same title bar; the clip fills the picture below the bar (cropped, never letterboxed).
/// The picture is driven by the film's clock, not by a player, so the live window, a held frame and the rendered
/// film all show the same frame: the clip is cut into stills once (see Frames) and the right one is shown.
private struct BeachVideo: View {
    static let size = VideoCall.size
    static let titleBar: CGFloat = 22
    /// The picture, below the title bar.
    static let video = CGSize(width: size.width, height: size.height - titleBar)
    /// The clip is 16:9, so filling the picture crops some sky and sand. Nudged down a little from centre so the
    /// horizon sits higher up, with sky, sea and foam all in view.
    private static let clipAspect: CGFloat = 16 / 9
    private static let clipHeight = video.width / clipAspect
    private static let clipNudge: CGFloat = 6

    static let place = "Duinbergen, Belgium"
    static let pin = "📍", town = "Duinbergen", country = "Belgium"

    /// For comparing looks: --beach-style 1 (magazine, the default), 2 (film title card) or 3 (postcard).
    static var style: Int = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--beach-style"), i + 1 < args.count, let n = Int(args[i + 1]), (1...3).contains(n) else { return 1 }
        return n
    }()

    private static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, design: NSFontDescriptor.SystemDesign = .default,
                             italic: Bool = false) -> NSFont {
        var descriptor = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        if let designed = descriptor.withDesign(design) { descriptor = designed }
        if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }
    private static func measure(_ s: String, _ font: NSFont, kern: CGFloat = 0) -> CGSize {
        let size = (s as NSString).size(withAttributes: [.font: font, .kern: kern])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    // 1. The travel title, bottom-right over a soft shade from that corner: the town, then "📍 Belgium" (or tracked
    // caps) under it, right-aligned, inset from the picture's edge and clear of the progress bar.
    /// One look of that title. Trims take off the line box above the town's capitals and below the second line's
    /// ink, so the title's frame (and Crabby's box around it) hugs what's drawn.
    struct MagLook {
        var town: NSFont, townKern: CGFloat = 0, townOpacity: Double = 1
        var caps = true, sub: NSFont, subKern: CGFloat = 0, subOpacity: Double
        var pin: NSFont, pinGap: CGFloat, pinLift: CGFloat = 0
        /// Between the town's baseline-and-descent box and the second line's box, and a hairline in it or not.
        var middle: CGFloat, rule = false
        var topTrim: CGFloat, footTrim: CGFloat = 0, subFootTrim: CGFloat = 0
        /// From the picture's right edge, and from the window's bottom edge to the title's foot.
        var right: CGFloat, bottom: CGFloat
        /// More box on the right, where Crabby's open claw ends.
        var claw: CGFloat = 3
        var shade: Double = 0.42, shadeReach: CGFloat = 0.75
    }
    /// For comparing looks of the title: --beach-variant a (serif italic, hairline), b (serif italic, air),
    /// c (serif upright, hairline), sleek1 (SF semibold, "📍 Belgium": the default), sleek2 (SF light, tracked caps)
    /// or sleek3 (small serif italic, tracked caps).
    static var magVariant: String = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--beach-variant"), i + 1 < args.count, magVariants.contains(args[i + 1]) else { return "sleek1" }
        return args[i + 1]
    }()
    static let magVariants = ["a", "b", "c", "sleek1", "sleek2", "sleek3"]
    static func magLook(_ v: String) -> MagLook {
        switch v {
        case "a", "b", "c":
            return MagLook(town: font(18, design: .serif, italic: v != "c"), townKern: -0.3, sub: font(8, .semibold), subKern: 2.5,
                           subOpacity: 0.8, pin: font(8), pinGap: 2.5, middle: v == "b" ? 6 : 8.5, rule: v != "b",
                           topTrim: 3, footTrim: 1, right: 10, bottom: 17)
        case "sleek2":
            // Cinematic: a light, tight town, wide-tracked small caps under it.
            return MagLook(town: font(19.5, .light), townKern: -0.5, sub: font(7.5, .medium), subKern: 3, subOpacity: 0.85,
                           pin: font(6), pinGap: 2.5, pinLift: 0.5, middle: 3.5, topTrim: 4.5, footTrim: 3.5, subFootTrim: 2,
                           right: 14, bottom: 23, claw: 4, shade: 0.36, shadeReach: 0.62)
        case "sleek3":
            // Refined serif: a smaller New York italic, airy, tracked caps.
            return MagLook(town: font(15, design: .serif, italic: true), townOpacity: 0.95, sub: font(7.5, .semibold), subKern: 2.5,
                           subOpacity: 0.8, pin: font(6), pinGap: 1, pinLift: 0.5, middle: 4, topTrim: 3, footTrim: 0.5, subFootTrim: 1.5,
                           right: 14, bottom: 21, claw: 4, shade: 0.36, shadeReach: 0.62)
        default:
            // Apple-style: SF semibold, a touch tight, "📍 Belgium" in plain regular under it, like a Photos memory.
            return MagLook(town: font(15, .semibold), townKern: -0.3, caps: false, sub: font(10), subOpacity: 0.75,
                           pin: font(7.5), pinGap: -0.5, pinLift: 0.5, middle: 1, topTrim: 3.5, footTrim: 2.5, subFootTrim: 1.5,
                           right: 14, bottom: 22, claw: 4, shade: 0.36, shadeReach: 0.62)
        }
    }
    private static var mag: MagLook { magLook(magVariant) }
    private static var magCountry: String { mag.caps ? country.uppercased() : country }
    private static var magTownSize: CGSize { measure(town, mag.town, kern: mag.townKern) }
    private static var magPinSize: CGSize { measure(pin, mag.pin) }
    private static var magSubSize: CGSize { measure(magCountry, mag.sub, kern: mag.subKern) }
    private static let magRuleWidth: CGFloat = 24
    /// The second line: the pin and the country, without the tracking SwiftUI leaves after the last letter.
    private static var magLine2: CGSize {
        CGSize(width: magPinSize.width + mag.pinGap + magSubSize.width - mag.subKern, height: max(magPinSize.height, magSubSize.height))
    }
    /// The town's width without the tracking SwiftUI leaves after its last letter.
    private static var magTownWidth: CGFloat { magTownSize.width - mag.townKern }

    // 2. Film title card: "DUINBERGEN" light and widely tracked, centred in the sky, "📍 Belgium" small under it.
    private static let cardTown = font(16, .light), cardTownKern: CGFloat = 5
    private static let cardSub = font(9), cardSubKern: CGFloat = 0.6
    private static let cardTownSize = measure(town.uppercased(), cardTown, kern: cardTownKern)
    private static let cardSubSize = measure(pin + " " + country, cardSub, kern: cardSubKern)
    private static let cardGap: CGFloat = 2

    // 3. Postcard: a cream tag, tilted a little, "📍 Duinbergen" in rounded bold, "Belgium" lighter under it.
    private static let postTown = font(12.5, .bold, design: .rounded), postPin = font(11)
    private static let postCountry = font(9.5, .medium, design: .rounded)
    private static let postPinSize = measure(pin, postPin), postTownSize = measure(town, postTown)
    private static let postCountrySize = measure(country, postCountry)
    private static let postPinGap: CGFloat = 2, postTilt: CGFloat = -4
    private static let postCard: CGSize = {
        let line1 = CGSize(width: postPinSize.width + postPinGap + postTownSize.width, height: max(postPinSize.height, postTownSize.height))
        return CGSize(width: max(line1.width, postPinSize.width + postPinGap + postCountrySize.width) + 16,
                      height: line1.height + postCountrySize.height - 2 + 8)
    }()

    /// The whole title, in window points.
    static var tagContent: CGRect {
        switch style {
        case 2:
            let width = max(cardTownSize.width - cardTownKern, cardSubSize.width - cardSubKern)
            let height = cardTownSize.height + cardGap + cardSubSize.height
            return CGRect(x: ((size.width - width) / 2).rounded(), y: titleBar + 8, width: width, height: height)
        case 3:
            // The tilted card's bounding box, bottom-right, right edge in line with the progress bar's end.
            let angle = abs(postTilt) * .pi / 180
            let width = ceil(postCard.width * cos(angle) + postCard.height * sin(angle))
            let height = ceil(postCard.width * sin(angle) + postCard.height * cos(angle))
            return CGRect(x: size.width - 12 - width, y: size.height - 22 - height, width: width, height: height)
        default:
            // Bottom-right, inset from the picture's edge, sitting clear above the progress bar.
            let width = max(magTownWidth, magLine2.width)
            let height = magTownSize.height - mag.topTrim - mag.footTrim + mag.middle + magLine2.height - mag.subFootTrim
            return CGRect(x: size.width - mag.right - width, y: size.height - mag.bottom - height, width: width, height: height)
        }
    }
    /// Crabby's box hugs the whole title, pin included, 3 pt all round. On the bottom-right title Crabby ends at the
    /// box's top-right corner, and his open claw reaches back in from it: a little more on the right keeps the
    /// town's last letter clear of it.
    static var tagBox: CGRect {
        var box = tagContent.insetBy(dx: -3, dy: -3)
        if style == 1 { box.size.width += mag.claw }
        return box
    }

    /// Seconds into the clip.
    let time: Double
    private var frames = Frames.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 5) {
                    ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.16)).frame(width: 7, height: 7) }
                    Spacer()
                }
                Text(verbatim: "wave-hello.mov").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .frame(height: Self.titleBar)
            ZStack(alignment: .bottom) {
                Color(red: 0.42, green: 0.47, blue: 0.52)
                if let frame = frames.frame(at: time) {
                    Image(decorative: frame, scale: 2)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.video.width, height: Self.clipHeight)
                        .offset(y: Self.clipNudge)
                        .frame(width: Self.video.width, height: Self.video.height)
                }
                if Self.style == 1 {
                    // A soft shade from the bottom-right corner only, so the title reads and the rest stays bright.
                    EllipticalGradient(stops: [.init(color: .black.opacity(Self.mag.shade), location: 0),
                                               .init(color: .black.opacity(Self.mag.shade * 0.48), location: 0.45),
                                               .init(color: .clear, location: 1)],
                                       center: .bottomTrailing, startRadiusFraction: 0, endRadiusFraction: Self.mag.shadeReach)
                        .frame(width: Self.video.width, height: Self.video.height)
                } else {
                    LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
                controls
            }
            .frame(width: Self.video.width, height: Self.video.height)
            .clipped()
        }
        .overlay(alignment: .topLeading) { tag }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.13))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        .objectShadow()
    }

    private var tag: some View {
        title
            .frame(width: Self.tagContent.width, height: Self.tagContent.height, alignment: .topLeading)
            .offset(x: Self.tagContent.minX, y: Self.tagContent.minY)
    }

    /// The travel title, the real pin emoji in it.
    @ViewBuilder private var title: some View {
        switch Self.style {
        case 2:
            VStack(spacing: Self.cardGap) {
                Text(verbatim: Self.town.uppercased()).font(Font(Self.cardTown)).tracking(Self.cardTownKern)
                    .fixedSize().frame(width: Self.cardTownSize.width - Self.cardTownKern, alignment: .leading)
                Text(verbatim: Self.pin + " " + Self.country).font(Font(Self.cardSub)).tracking(Self.cardSubKern)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize().frame(width: Self.cardSubSize.width - Self.cardSubKern, alignment: .leading)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.3), radius: 2, y: 0.5)
            .frame(width: Self.tagContent.width)
        case 3:
            VStack(alignment: .leading, spacing: -2) {
                HStack(spacing: Self.postPinGap) {
                    Text(verbatim: Self.pin).font(Font(Self.postPin))
                    Text(verbatim: Self.town).font(Font(Self.postTown))
                }
                Text(verbatim: Self.country).font(Font(Self.postCountry))
                    .foregroundStyle(Color(red: 0.22, green: 0.17, blue: 0.14).opacity(0.6))
                    .padding(.leading, Self.postPinSize.width + Self.postPinGap)
            }
            .fixedSize()
            .foregroundStyle(Color(red: 0.22, green: 0.17, blue: 0.14))
            .frame(width: Self.postCard.width, height: Self.postCard.height)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(red: 1, green: 0.973, blue: 0.918)))
            .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1)
            .rotationEffect(.degrees(Self.postTilt))
            .frame(width: Self.tagContent.width, height: Self.tagContent.height)
        default:
            let look = Self.mag
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: Self.town).font(Font(look.town)).tracking(look.townKern)
                    .fixedSize().frame(width: Self.magTownWidth, alignment: .leading)
                    .foregroundStyle(.white.opacity(look.townOpacity))
                    .padding(.bottom, -look.footTrim)
                if look.rule {
                    Rectangle().fill(.white.opacity(0.5)).frame(width: Self.magRuleWidth, height: 0.5)
                        .padding(.vertical, (look.middle - 0.5) / 2)
                } else {
                    Color.clear.frame(width: 1, height: look.middle)
                }
                HStack(alignment: .firstTextBaseline, spacing: look.pinGap) {
                    Text(verbatim: Self.pin).font(Font(look.pin)).offset(y: -look.pinLift)
                    Text(verbatim: Self.magCountry).font(Font(look.sub)).tracking(look.subKern)
                        .fixedSize().frame(width: Self.magSubSize.width - look.subKern, alignment: .leading)
                        .foregroundStyle(.white.opacity(look.subOpacity))
                }
                .padding(.bottom, -look.subFootTrim)
            }
            .fixedSize()
            .padding(.top, -look.topTrim)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            .frame(width: Self.tagContent.width, height: Self.tagContent.height, alignment: .topTrailing)
        }
    }

    /// A pause button and the progress bar, moving with the clip.
    private var controls: some View {
        HStack(spacing: 7) {
            Image(systemName: "pause.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
            GeometryReader { bar in
                let done = min(max(time / Frames.clipLength, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.3))
                    Capsule().fill(.white).frame(width: max(3, bar.size.width * done))
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    /// The clip as stills, 30 a second at 2× the view, made once when the welcome film starts and let go when
    /// it closes (about 100 frames, some 65 MB). Only the part an example shows is cut.
    @MainActor @Observable
    final class Frames {
        static let shared = Frames()
        static let clipLength = 3.9
        private static let fps = 30.0
        private static let shown = 3.4

        private(set) var images: [CGImage] = []
        private var loading: Task<Void, Never>?

        func frame(at t: Double) -> CGImage? {
            guard !images.isEmpty else { return nil }
            return images[min(max(Int(t * Self.fps), 0), images.count - 1)]
        }

        func load() async {
            if !images.isEmpty { return }
            if let loading { return await loading.value }
            let count = Int((Self.shown * Self.fps).rounded(.up))
            // Fills the picture's width at 2×; the height past the picture is cropped when shown.
            let size = CGSize(width: BeachVideo.video.width * 2, height: BeachVideo.video.width * 2 * 9 / 16)
            let task = Task { images = await Self.cut(count, at: Self.fps, size: size) }
            loading = task
            await task.value
            loading = nil
        }

        func drop() {
            loading?.cancel()
            loading = nil
            images = []
        }

        private nonisolated static func cut(_ count: Int, at fps: Double, size: CGSize) async -> [CGImage] {
            guard let url = Bundle.main.url(forResource: "welcome-beach", withExtension: "mp4") else { return [] }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = size
            var images: [CGImage] = []
            for i in 0..<count {
                if Task.isCancelled { return [] }
                guard let (image, _) = try? await generator.image(at: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps))) else { break }
                images.append(image)
            }
            return images
        }
    }
}

/// A spreadsheet with column letters and row numbers. Every crab walks sideways; one of them snips a lot.
private struct Sheet: View {
    static let size = CGSize(width: 270, height: 124)
    private let rows = [["Crab", "Walks", "Snips a day"], ["Hermit", "Sideways", "12"], ["Fiddler", "Sideways", "40"], ["Crabby", "Sideways", "1,204"]]
    private let widths: [CGFloat] = [80, 80, 92]
    private let line = Color.primary.opacity(0.08)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 18)
                ForEach(0..<3) { c in
                    Text(["A", "B", "C"][c]).frame(width: widths[c])
                }
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.tertiary)
            .frame(height: 16)
            .background(Color.primary.opacity(0.04))
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    Text("\(r + 1)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .frame(width: 18, height: 26)
                        .background(Color.primary.opacity(0.04))
                    ForEach(0..<3) { c in
                        Text(rows[r][c])
                            .font(.system(size: 11.5, weight: r == 0 ? .semibold : .regular))
                            .monospacedDigit()
                            .frame(width: widths[c] - 16, height: 26, alignment: c == 2 ? .trailing : .leading)
                            .padding(.horizontal, 8)
                            .overlay(alignment: .leading) { Rectangle().fill(line).frame(width: 0.5) }
                    }
                }
                .overlay(alignment: .top) { Rectangle().fill(line).frame(height: 0.5) }
                .background(r == 3 ? coral.opacity(0.08) : .clear)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .objectShadow()
    }
}

/// The white surface every object in the film shares.
private extension View {
    func objectCard(_ size: CGSize) -> some View {
        frame(width: size.width, height: size.height)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .objectShadow()
    }
}

/// The party flyer, the way you'd really see it: a friend sent it in a chat. Crabby pinches the date off the picture.
private struct Poster: View {
    static let size = CGSize(width: 270, height: 146)

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Image("WelcomePoster")
                .resizable()
                .interpolation(.high)
                .frame(width: 90, height: 135)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                bubble("u coming??")
                bubble("dress code: claws out")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .objectCard(Self.size)
    }

    private func bubble(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.primary.opacity(0.08)))
    }
}

/// An invitation, with a little calendar page for the date.
private struct Ticket: View {
    static let size = CGSize(width: 270, height: 100)

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text("SAT").font(.system(size: 8.5, weight: .bold)).kerning(0.8)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 15)
                    .background(coral)
                Text("14").font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.black.opacity(0.85))
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 46, height: 52)
            .background(Color(white: 0.985))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 3) {
                Text("Low Tide Disco").font(.system(size: 14, weight: .semibold))
                Text("Saturday 14 June, 9 pm").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.75))
                Text("Pier 3 · claws in the air").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .objectCard(Self.size)
    }
}

/// A video call where someone shares their screen: the link is in a picture of a slide, so normal copy can't reach it.
private struct VideoCall: View {
    static let size = CGSize(width: 270, height: 126)

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 5) {
                    ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.16)).frame(width: 7, height: 7) }
                    Spacer()
                }
                Text("Cora is presenting").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .frame(height: 22)
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Don’t be shellfish.").font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.95))
                    Spacer(minLength: 0)
                    Text("Slides and notes:").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
                    Text(verbatim: "example.com/share").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(width: 192, height: 96, alignment: .leading)
                // A deeper shade of the app icon's Lagoon sea, so white text reads on it.
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(red: 0.0, green: 0.48, blue: 0.60)))
                VStack(spacing: 6) {
                    tile("CP", coral)
                    tile("HM", Color(red: 0.30, green: 0.52, blue: 0.86))
                }
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.13))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        .objectShadow()
    }

    private func tile(_ initials: String, _ color: Color) -> some View {
        Text(initials)
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Circle().fill(color))
            .frame(width: 56, height: 45)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(white: 0.21)))
    }
}

/// A contact card for the crab in charge.
private struct BusinessCard: View {
    static let size = CGSize(width: 260, height: 112)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Text("CP")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(LinearGradient(colors: [coral.opacity(0.85), coral], startPoint: .top, endPoint: .bottom)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Cora Pincher").font(.system(size: 14, weight: .semibold))
                    Text("Chief Claw Officer").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Rectangle().fill(.primary.opacity(0.08)).frame(height: 0.5)
            HStack(spacing: 10) {
                Text("email").font(.system(size: 10.5)).foregroundStyle(.tertiary).frame(width: 30, alignment: .leading)
                Text(verbatim: "cora@example.com").font(.system(size: 12)).foregroundStyle(Color(nsColor: .linkColor))
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .objectCard(Self.size)
    }
}

/// A notice by the harbour with a working QR code.
private struct TidePoster: View {
    static let size = CGSize(width: 260, height: 112)

    var body: some View {
        HStack(spacing: 14) {
            QRPicture(for: "https://example.com/menu", size: 84)
            VStack(alignment: .leading, spacing: 3) {
                Text("TABLE 7").font(.system(size: 9, weight: .bold)).kerning(1.2).foregroundStyle(coral)
                Text("The Salty Pier").font(.system(size: 16, weight: .semibold, design: .serif))
                Text("Scan for the menu").font(.system(size: 11)).foregroundStyle(.secondary)
                Text("Crabs eat free").font(.system(size: 10, weight: .medium).italic()).foregroundStyle(.tertiary).padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .objectCard(Self.size)
    }
}

/// A dark code editor with line numbers and four lines of Swift about how crabs get anywhere.
private struct CodeEditor: View {
    static let size = CGSize(width: 270, height: 120)

    var body: some View {
        let keyword = Color(red: 0.99, green: 0.42, blue: 0.66), type = Color(red: 0.45, green: 0.80, blue: 0.95)
        let plain = Color(white: 0.9), call = Color(red: 0.66, green: 0.88, blue: 0.58), gutter = Color(white: 0.4)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.16)).frame(width: 7, height: 7) }
            }
            .padding(.leading, 10)
            .frame(height: 22)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .trailing, spacing: 4) { ForEach(1..<5) { Text("\($0)") } }.foregroundStyle(gutter)
                VStack(alignment: .leading, spacing: 4) {
                    Text(keyword: "func ", keyword) + Text("walk").foregroundColor(call) + Text("(to place: ").foregroundColor(plain) + Text("Place").foregroundColor(type) + Text(") {").foregroundColor(plain)
                    Text("  // forwards was never an option").foregroundColor(Color(white: 0.5))
                    Text("  ").foregroundColor(plain) + Text("move").foregroundColor(call) + Text("(").foregroundColor(plain) + Text(".sideways").foregroundColor(type) + Text(", to: place)").foregroundColor(plain)
                    Text("}").foregroundColor(plain)
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .padding(.leading, 12)
            .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(red: 0.13, green: 0.13, blue: 0.16)))
        .objectShadow()
    }
}

private extension Text {
    init(keyword: String, _ color: Color) { self = Text(keyword).foregroundColor(color) }
}

/// A QR code drawn with Core Image.
/// A QR code drawn as plain squares, worked out once: crisp at rest, and steady while the film fades and scales it
/// (a bitmap redrawn every frame made the little blocks shimmer and shift).
private struct QRPicture: View {
    let size: CGFloat
    private let modules: [[Bool]]

    init(for text: String, size: CGFloat) {
        self.size = size
        modules = Self.cache[text] ?? Self.make(text)
    }

    var body: some View {
        let n = modules.count
        let cell = n > 0 ? floor(size / CGFloat(n)) : 1   // whole points per block, so every block is the same size
        let side = cell * CGFloat(n)
        Path { path in
            for (y, row) in modules.enumerated() {
                for (x, dark) in row.enumerated() where dark {
                    path.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
        }
        .fill(.black)
        .frame(width: side, height: side)
        .background(.white)
        .frame(width: size, height: size)
        .background(.white)
    }

    @MainActor private static var cache: [String: [[Bool]]] = [:]

    @MainActor private static func make(_ text: String) -> [[Bool]] {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return [] }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return [] }
        let rep = NSBitmapImageRep(cgImage: cg)
        let grid = (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).map { x in (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.5 }
        }
        cache[text] = grid
        return grid
    }
}

// MARK: Step 2: Screen Recording

private struct PermissionStep: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        StepLayout(title: model.canSee ? "You’re all set" : "Crabby needs screen access",
                   subtitle: model.canSee
                   ? "Thanks! Crabby only looks inside the box you drag,\nand nothing ever leaves your Mac."
                   : "Switch on Copycrab in System Settings,\nso it can see what you pinch.") {
            PermissionScene(isOn: model.canSee, confettiAt: model.confettiAt)
        } controls: {
            Group {
                if model.canSee {
                    // The title and the switch already say it's on; the space goes to the other bit of setup.
                    Toggle("Open Copycrab at login", isOn: $model.openAtLogin)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .onAppear { model.offeredLogin = true }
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
                    Label("It only ever looks inside the box you drag.", systemImage: "rectangle.dashed")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .labelStyle(QuietLabel())
                }
            }
            .transition(.opacity)
        }
    }
}

/// A small System Settings window with the Copycrab switch. Crabby sits below it: pointing it out and fidgeting
/// while it's off, dancing once it's on.
private struct PermissionScene: View {
    let isOn: Bool
    var confettiAt: Date? = nil
    /// For the film: draw this moment, seconds after the switch came on, instead of following the clock.
    var filmTime: Double? = nil
    @State private var pulse = false
    @State private var since = Date.now

    /// The window and Crabby together sit in the middle of the stage (Crabby hangs off its right edge).
    private let origin = CGPoint(x: 52, y: 36)
    private let size = CGSize(width: 340, height: 158)

    var body: some View {
        ZStack(alignment: .topLeading) {
            MiniWindow(size: size) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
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
                    .frame(width: 96, alignment: .topLeading)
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

            // Crabby as the pointer, its claw resting by the switch. Once it's on, a click of the claw and a smile.
            if let filmTime {
                crabby(t: filmTime, throwing: filmTime)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: CrabCursor.reduceMotion)) { context in
                    let t = CrabCursor.reduceMotion ? 1 : context.date.timeIntervalSince(since)
                    // Reduce Motion: no confetti, just the happy face.
                    let throwing = CrabCursor.reduceMotion ? nil : confettiAt.map { context.date.timeIntervalSince($0) }
                    crabby(t: t, throwing: throwing)
                }
                .onChange(of: isOn) { _, _ in since = .now }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }

    /// `throwing`: seconds since the switch came on, while the confetti is still in the air.
    @ViewBuilder private func crabby(t: Double, throwing: Double?) -> some View {
        let throwing = throwing.flatMap { isOn && $0 < Confetti.done ? $0 : nil }
        ZStack(alignment: .topLeading) {
            if let throwing { Confetti(t: throwing - Confetti.release, from: CGPoint(x: 381, y: 138)) }
            CursorCrab(pose: crab(t, throwing: throwing), tip: CGPoint(x: 378, y: 138 + (isOn ? 0 : sin(t * 1.6) * 1.0)), scale: 1.45)
        }
    }

    /// Off: Crabby can't see, eyes shut, waiting by the switch. On: the eyes pop open, a happy look,
    /// then it looks around at everything it can see now, and gives a little snip-snip.
    private func crab(_ t: Double, throwing: Double? = nil) -> CrabCursor.Pose {
        var pose = CrabCursor.Pose(clawOpen: true, eyes: .look(dx: -1, dy: -1))
        guard isOn else {
            // Dozing, the same way Crabby naps in the app: sat down, heavy lids, z's drifting up.
            let frame = Int(t / 0.55) % 4
            pose.eyes = .sleepy
            pose.mouth = .flat
            pose.sitting = true
            pose.extra = frame == 0 ? .none : .zzz(frame - 1)
            return pose
        }
        if t < 0.4 { pose.eyes = .wide; pose.mouth = .open; return pose }
        if let throwing, throwing < 1.4 {
            // The throw: a lean back, a flick the other way as the pinch lets go, then upright to watch it fall.
            // Leaning turns around the claw tip, so Crabby itself never moves.
            pose.eyes = .happy
            pose.lean = throwing < Confetti.release - 0.1 ? 0 : throwing < Confetti.release ? 1 : throwing < Confetti.release + 0.16 ? -1 : 0
            pose.mouth = throwing >= Confetti.release && throwing < Confetti.release + 0.4 ? .open : .smile
            return pose
        }
        if t < 1.4 { pose.eyes = .happy; pose.hop = t < 0.7; return pose }
        let cycle = (t - 1.4).truncatingRemainder(dividingBy: 5.6)
        switch cycle {
        case ..<0.9: pose.eyes = .look(dx: -1, dy: 0)
        case ..<1.8: pose.eyes = .look(dx: 1, dy: -1)
        case ..<2.7: pose.eyes = .look(dx: 0, dy: 0)
        case ..<2.82: pose.eyes = .blink
        case ..<3.6: pose.eyes = .look(dx: 0, dy: 0)
        case ..<4.4:
            // Snip snip.
            pose.eyes = .happy
            pose.clawOpen = !((cycle > 3.7 && cycle < 3.85) || (cycle > 4.0 && cycle < 4.15))
        default: pose.eyes = .look(dx: -1, dy: -1)
        }
        return pose
    }

    private func row(icon: AnyView, name: AnyView, on: Bool, highlight: Bool) -> some View {
        HStack(spacing: 8) {
            icon
            name
            Spacer()
            Capsule()
                .fill(on ? AnyShapeStyle(Color(nsColor: .systemBlue)) : AnyShapeStyle(Color.primary.opacity(0.12)))
                // Whole-point sizes (28 × 16, a 12 pt knob 2 pt in), so it sits on exact pixels on any screen.
                .frame(width: 28, height: 16)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(.white)
                        .frame(width: 12, height: 12)
                        .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                        .padding(2)
                }
                .background {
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
    @State private var since = Date.now

    private var done: Bool { model.pinched != nil }
    /// The "here's how" rounds: until the shortcut's been pressed (and only when a pinch can work).
    private var showingHow: Bool { !model.pressedShortcut && !done && model.canSee }

    private var subtitle: String {
        if model.missed && !done { return "No text in that box. Drag right over one of the cards." }
        if done { return "It’s on your clipboard. Try another card, or one of these tricks:" }
        return "Press your shortcut, then drag over any card.\nCrabby treats each one differently."
    }

    var body: some View {
        StepLayout(title: done ? "Nice one!" : "Your turn to pinch!", subtitle: subtitle, stageHeight: 196) {
            TryScene(demo: showingHow, since: since)
        } controls: {
            if done {
                HStack(spacing: 10) {
                    Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), pennant: true),
                          title: "One-liner", detail: "Hold ⇧ · makes one line", tried: model.triedOneLine)
                    Trick(pose: CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), ninja: true),
                          title: "Secret pinch", detail: "Hold ⌥ · skips history", tried: model.triedSecret)
                }
                .transition(.opacity)
            } else {
                VStack(spacing: 9) {
                    if changing {
                        ShortcutRecorder(compact: true) { withAnimation(.snappy) { changing = false } }
                            .frame(height: 44)
                    } else {
                        // The keys press down as they're held (wherever the person is typing), and all three
                        // together when the shortcut goes off.
                        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                            let held = NSEvent.modifierFlags
                            let fired = model.shortcutAt.map { context.date.timeIntervalSince($0) < 0.45 } ?? false
                            // Part of the "here's how": the keys play the shortcut before Crabby drags.
                            let round = showingHow && !CrabCursor.reduceMotion ? TryDemo.round(context.date.timeIntervalSince(since)) : nil
                            let keys = keycaps
                            HStack(spacing: 7) {
                                ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                                    Keycap(key.label, pressed: fired || key.modifier.map { held.contains($0) } == true
                                           || round.map { TryDemo.pressed(index, of: keys.count, at: $0) } == true)
                                }
                            }
                        }
                        .frame(height: 44)
                        .accessibilityElement()
                        .accessibilityLabel("Shortcut \(shortcut.current.display)")
                    }
                    HStack(spacing: 10) {
                        // Off, the pinch can't work yet: that's the only thing worth a line. (The shortcut can
                        // still be changed in Settings.)
                        if model.canSee {
                            Button(changing ? "Cancel" : "Change Shortcut") { withAnimation(.snappy) { changing.toggle() } }
                                .buttonStyle(.link)
                        } else {
                            Label("Screen Recording is off", systemImage: "exclamationmark.triangle.fill")
                                .labelStyle(QuietLabel())
                                .foregroundStyle(.orange)
                            Button("Turn On") { model.go(to: 1) }
                                .buttonStyle(.link)
                        }
                    }
                    .font(.system(size: 11.5))
                }
                .transition(.opacity)
            }
        }
    }

    /// "⇧⌘2" as separate keys: each modifier (with the flag that holds it down), then the key.
    private var keycaps: [(label: String, modifier: NSEvent.ModifierFlags?)] {
        let s = shortcut.current
        var keys: [(String, NSEvent.ModifierFlags?)] = []
        if s.flags.contains(.control) { keys.append(("⌃", .control)) }
        if s.flags.contains(.option) { keys.append(("⌥", .option)) }
        if s.flags.contains(.shift) { keys.append(("⇧", .shift)) }
        if s.flags.contains(.command) { keys.append(("⌘", .command)) }
        return keys.map { (label: $0.0, modifier: $0.1) } + [(label: s.keyName, modifier: nil)]
    }

    private struct Trick: View {
        let pose: CrabCursor.Pose
        let title: String
        let detail: String
        let tried: Bool

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            HStack(spacing: 4) {
                // The same slot in both cards, so they match: crabs the same distance from the edge, text starting
                // at the same place. 45 points is just enough for the one-liner's pennant (its drawing ends at 44.5).
                Image(nsImage: CrabCursor.image(pose))
                    .frame(width: 45, alignment: .leading)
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
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .frame(width: 230)
            .background(shape.fill(.primary.opacity(0.04)))
            .accessibilityElement(children: .combine)
        }
    }
}

/// A key on a keyboard: a flat white cap with a crisp edge.
private struct Keycap: View {
    let label: String
    /// Held down, like a real key under a finger: the top sinks onto its base and darkens a touch.
    var pressed = false
    init(_ label: String, pressed: Bool = false) {
        self.label = label
        self.pressed = pressed
    }
    @Environment(\.colorScheme) private var colorScheme

    /// How far the top stands above its base, and how far it goes down when pressed.
    private let depth: CGFloat = 4
    private let travel: CGFloat = 3

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let dark = colorScheme == .dark
        // The top: a face lit from above, a hairline edge, the label.
        let top = Text(label)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(.primary.opacity(0.85))
            .frame(minWidth: 44, minHeight: 38)
            .padding(.horizontal, label.count > 1 ? 10 : 0)
            .background(shape.fill(LinearGradient(colors: dark
                    ? [Color(white: pressed ? 0.27 : 0.31), Color(white: pressed ? 0.24 : 0.27)]
                    : [Color(white: pressed ? 0.95 : 1), Color(white: pressed ? 0.92 : 0.965)],
                startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.1), lineWidth: 0.75))
        top
            .offset(y: pressed ? travel : 0)
            // The base: the key's side, showing below the top until it's pressed down onto it.
            .background(alignment: .top) {
                shape.fill(dark ? Color(white: 0.15) : Color(white: 0.8))
                    .overlay(shape.strokeBorder(Color.black.opacity(dark ? 0.35 : 0.08), lineWidth: 0.75))
                    .offset(y: depth)
                    .shadow(color: .black.opacity(dark ? 0.45 : 0.1), radius: 2, y: depth + 1)
            }
            .padding(.bottom, depth)
            .animation(.easeOut(duration: 0.07), value: pressed)
    }
}

/// Four things to pinch, each a kind of catch: a date, a colour, a table and a link.
/// The try-it step's "here's how", in rounds: the shortcut's keys press down one after another as if played,
/// then a ghost Crabby drags a box over the first card. The first round starts a moment after the step shows.
private enum TryDemo {
    static let delay = 2.0
    /// The keys take this long, then the drag starts.
    static let keys = 1.2
    static let cycle = 5.6

    /// Seconds into the current round, or nil before the first.
    static func round(_ elapsed: Double) -> Double? {
        elapsed < delay ? nil : (elapsed - delay).truncatingRemainder(dividingBy: cycle)
    }

    /// Whether key `index` of `count` is down: the modifiers go down one by one and stay down while the last key
    /// taps, then all come up together.
    static func pressed(_ index: Int, of count: Int, at round: Double) -> Bool {
        let step = 0.22
        let down = Double(index) * step
        return index == count - 1 ? round >= down && round < down + 0.2 : round >= down && round < 0.9
    }
}

private struct TryScene: View {
    /// Show how: a ghost Crabby drags a box over the first card, now and then, until the shortcut is pressed.
    var demo = false
    /// When the step appeared (the demo's rounds count from here).
    var since = Date.now
    /// For the film: draw this moment of a round instead of following the clock.
    var filmTime: Double? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Card {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Beach clean-up").font(.system(size: 13, weight: .semibold))
                            Text("Saturday 14 June, 10 am").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.75))
                        }
                    }
                    Card {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(coral).frame(width: 24, height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 1))
                            Text("#FF5C45").font(.system(size: 15, weight: .medium, design: .monospaced))
                        }
                    }
                }
                GridRow {
                    Card {
                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 3) {
                            GridRow { Text("Hermit"); Text("10 legs") }
                            GridRow { Text("Fiddler"); Text("10 legs") }
                            GridRow { Text("Coconut"); Text("10 legs") }
                        }
                        .font(.system(size: 11.5))
                    }
                    Card {
                        Text("wikipedia.org/wiki/Crab")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color(nsColor: .linkColor))
                            .underline(color: Color(nsColor: .linkColor).opacity(0.35))
                            .fixedSize()
                    }
                }
            }
            .offset(x: (stageSize.width - 2 * 192 - 12) / 2, y: 17)

            if demo {
                if let filmTime {
                    DragDemo(t: filmTime - TryDemo.keys)
                } else {
                    TimelineView(.animation(minimumInterval: 1 / 60, paused: CrabCursor.reduceMotion)) { context in
                        // Reduce Motion: the box stays drawn, Crabby at its corner.
                        if CrabCursor.reduceMotion {
                            DragDemo(t: 1.9)
                        } else if let round = TryDemo.round(context.date.timeIntervalSince(since)) {
                            DragDemo(t: round - TryDemo.keys)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .frame(width: stageSize.width, height: 196, alignment: .topLeading)
    }

    /// The move, shown: Crabby comes in at the top left of the first card's text, drags a box down over it
    /// (the same soft grey box a real pinch draws), holds it a moment, then fades, and after a pause does it again.
    private struct DragDemo: View {
        let t: Double

        private let start = CGPoint(x: 45, y: 24)
        private let end = CGPoint(x: 223, y: 84)

        var body: some View {
            let c = t
            // 0–0.35 Crabby fades in, 0.35–0.6 claw closes, 0.6–1.6 drag, 1.6–2.3 hold, 2.3–2.7 fade, then rest.
            let opacity = c < 0.35 ? max(0, c / 0.35) : c < 2.3 ? 1 : max(0, 1 - (c - 2.3) / 0.4)
            let p = min(1, max(0, (c - 0.6) / 1.0))
            let eased = p * p * (3 - 2 * p)
            let corner = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
            let box = CGRect(x: start.x, y: start.y, width: corner.x - start.x, height: corner.y - start.y)
            ZStack(alignment: .topLeading) {
                if box.width > 0.5 {
                    Rectangle().fill(Color(white: 0.55, opacity: 0.32))
                        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1))
                        .frame(width: box.width, height: box.height)
                        .offset(x: box.minX, y: box.minY)
                }
                CursorCrab(pose: CrabCursor.Pose(clawOpen: c < 0.35 || c > 1.9, eyes: .look(dx: 1, dy: 1)), tip: corner, scale: 1)
            }
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct Card<Content: View>: View {
        @ViewBuilder var content: Content
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            content
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .frame(width: 192, height: 76, alignment: .leading)
                .background(shape.fill(Color(nsColor: .textBackgroundColor)))
                .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.07), radius: 10, y: 5)
                .shadow(color: .black.opacity(0.04), radius: 1, y: 0.5)
        }
    }
}

// MARK: Rendering the film for the README

/// For the README: --render-film DIR [FPS] writes the welcome film as PNG frames (stage and all,
/// light look, 2× pixels), then quits. Nothing in the app calls this otherwise. With --no-hello it skips
/// Crabby's hi and renders one lap of the six catches as the film loops them, so the frames loop seamlessly.
@MainActor
/// Crabby's pinch of confetti for "You're all set": a few snips of text and dots in the crab's colours, tossed
/// up from the claw. They fall back with a little spin, land on the bottom of the stage with a small bounce,
/// lie there flat for a moment, then fade. Drawn from a fixed set, so it's the same toss every time (and the
/// same in the film).
private struct Confetti: View {
    /// Seconds since the toss (negative: not yet).
    let t: Double
    let from: CGPoint

    /// Seconds after the switch comes on that the claw lets go, and by when it's all over (the last bit
    /// lands after about 1.3 s, then they all lie still a moment and fade together).
    static let release = 0.55
    private static let rest = 2.6
    private static let fade = 0.5
    static let done = release + rest + fade

    private static let gravity = 640.0
    /// Sideways drift slows in the air, and stops quickly once a bit has landed.
    private static let drag = 1.6
    private static let friction = 7.0
    /// The stage's bottom edge, just inside its hairline border.
    private static let floor = stageSize.height - 0.5

    private struct Piece {
        let vx, vy, spin, angle, delay: Double
        let snip: Bool
        let color: Color
        /// How it lies once landed: near flat, a few degrees either way.
        let restingAngle: Double
    }

    private static let colors = [coral, Color(red: 0.96, green: 0.77, blue: 0.43), Color(red: 0.25, green: 0.64, blue: 0.80)]

    private static let pieces: [Piece] = {
        var seed: UInt64 = 0x5EA5_1DE5
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<18).map { i in
            Piece(vx: -165 + random() * 200, vy: -330 + random() * 120, spin: (random() - 0.5) * 14,
                  angle: random() * .pi, delay: random() * 0.07, snip: i % 3 != 2, color: colors[i % colors.count],
                  restingAngle: (random() - 0.5) * 0.5)
        }
    }()

    var body: some View {
        Canvas { context, _ in
            guard t > 0 else { return }
            let fading = max(0, min(1, (Self.rest + Self.fade - t) / Self.fade))
            for piece in Self.pieces {
                let s = t - piece.delay
                guard s > 0 else { continue }
                let (point, angle) = Self.place(piece, from: from, at: s)
                var layer = context
                layer.opacity = fading
                layer.translateBy(x: point.x, y: point.y)
                layer.rotate(by: .radians(angle))
                let grow = min(1, 0.45 + s / 0.08 * 0.55)
                layer.scaleBy(x: grow, y: grow)
                let shape = piece.snip
                    ? Path(roundedRect: CGRect(x: -4, y: -1.4, width: 8, height: 2.8), cornerRadius: 1.4)
                    : Path(ellipseIn: CGRect(x: -2, y: -2, width: 4, height: 4))
                layer.fill(shape, with: .color(piece.color))
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where a bit is `s` seconds after it left the claw: up and over, down onto the floor, one small bounce,
    /// a short slide, then still.
    private static func place(_ piece: Piece, from: CGPoint, at s: Double) -> (CGPoint, Double) {
        // Half its height as it lies, so it rests on the floor itself (a tilted snip on its lowest corner).
        let tilt = abs(piece.restingAngle)
        let lie = piece.snip ? 1.4 * cos(tilt) + 4 * sin(tilt) : 2.0
        let floor = Self.floor - lie
        // When it first reaches the floor: from + vy·s + g·s²/2 = floor.
        let drop = floor - from.y
        let landing = (-piece.vy + (piece.vy * piece.vy + 2 * gravity * drop).squareRoot()) / gravity
        func driftX(_ s: Double) -> Double { from.x + piece.vx * (1 - exp(-drag * s)) / drag }
        let spun = piece.angle + piece.spin * min(s, landing)
        guard s > landing else {
            return (CGPoint(x: driftX(s), y: from.y + piece.vy * s + 0.5 * gravity * s * s), spun)
        }
        // Landed: a bounce a fifth as fast as the fall, the drift dying away, and the spin easing to lying flat.
        let after = s - landing
        let up = 0.2 * (piece.vy + gravity * landing)
        let bounce = 2 * up / gravity
        let y = after < bounce ? floor - (up * after - 0.5 * gravity * after * after) : floor
        let slide = piece.vx * exp(-drag * landing)
        let x = driftX(landing) + slide * (1 - exp(-friction * after)) / friction
        // The nearest way to lie flat (a snip lies either way round; a dot doesn't mind).
        let flat = (spun / .pi).rounded() * .pi + piece.restingAngle
        let settle = min(1, after / 0.3)
        let eased = 1 - (1 - settle) * (1 - settle)
        return (CGPoint(x: x, y: y), spun + (flat - spun) * eased)
    }
}

/// For checking the confetti: Copycrab --render-confetti DIR writes the "You're all set" picture, the switch
/// coming on and Crabby's toss, as 2x PNG frames at 60 fps.
@MainActor func renderConfettiFilm(to dir: String) {
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let fps = 60.0, lead = 0.6, length = lead + Confetti.done + 0.4
    for i in 0..<Int(length * fps) {
        let t = Double(i) / fps - lead
        let view = Stage { PermissionScene(isOn: t >= 0, filmTime: max(t, 0) + (t < 0 ? 1.2 + t : 0)) }
            .padding(20)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent(String(format: "f%04d.png", i)) as CFURL,
                                                         "public.png" as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

/// For checking the try-it demo: Copycrab --render-trydemo DIR writes two rounds of it as 2x PNG frames at 60 fps.
@MainActor func renderTryDemoFilm(to dir: String) {
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let fps = 60.0
    for i in 0..<Int(2 * TryDemo.cycle * fps) {
        let round = (Double(i) / fps).truncatingRemainder(dividingBy: TryDemo.cycle)
        let keys = ["⇧", "⌘", "2"]
        let view = VStack(spacing: 18) {
            Stage(height: 196) { TryScene(demo: true, filmTime: round) }
            HStack(spacing: 7) {
                ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                    Keycap(key, pressed: TryDemo.pressed(index, of: keys.count, at: round))
                }
            }
        }
            .padding(20)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent(String(format: "f%04d.png", i)) as CFURL,
                                                         "public.png" as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

/// Cuts the beach video into stills before the film is rendered offline (the live film does this on appear).
@MainActor func welcomeFilmReady() async { await BeachVideo.Frames.shared.load() }

@MainActor func renderWelcomeFilm(to dir: String, fps: Double = 30, skipHello: Bool = false) {
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let scene = IntroScene()
    let length = skipHello ? scene.filmLength - scene.helloLength : scene.filmLength
    // A hair past the lap boundary, so rounding doesn't land frame 0 on the end of the lap before.
    let start = skipHello ? scene.filmLength + 0.01 : 0
    let count = Int((length * fps).rounded())
    for i in 0..<count {
        let view = Stage(dots: false) { scene.filmFrame(at: start + Double(i) / fps) }
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent(String(format: "f%04d.png", i)) as CFURL,
                                                         "public.png" as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
    print("rendered \(count) frames, \(length) s")
}

private extension IntroScene {
    /// The hello plus every example once; after this the film loops back to the first example.
    var filmLength: Double { hello + each * Double(examples.count) }
    var helloLength: Double { hello }
    func filmFrame(at t: Double) -> some View { frame(at: t) }
}

/// For checking the place catch against the film: the beach picture with its travel title drawn on it, the way
/// the screen shows it, as a picture at `scale` (1 or 2). `tight` crops to Crabby's box around the title,
/// otherwise the whole picture. Used by `--pin-ocr-test`.
@MainActor func beachTitleImage(scale: CGFloat, tight: Bool) async -> CGImage? {
    await BeachVideo.titleImage(scale: scale, tight: tight)
}

extension BeachVideo {
    /// The picture as the screen shows it (the real view, title and all, at 2.5 s into the clip), cropped.
    @MainActor static func titleImage(scale: CGFloat, tight: Bool) async -> CGImage? {
        await Frames.shared.load()
        let renderer = ImageRenderer(content: BeachVideo(time: 2.5).environment(\.colorScheme, .light))
        renderer.scale = scale
        guard let whole = renderer.cgImage else { return nil }
        // Window points; the picture starts below the title bar.
        let area = tight ? tagBox : CGRect(x: 0, y: titleBar, width: video.width, height: video.height)
        return whole.cropping(to: CGRect(x: area.minX * scale, y: area.minY * scale,
                                         width: area.width * scale, height: area.height * scale).integral)
    }
}

/// For comparing the beach title's looks: Copycrab --render-beach-styles DIR writes a 2x still of the film at the beach
/// notice for each style (style-1.png …), the three side by side (style-compare.png), and reads each title like a pinch.
@MainActor func renderBeachStyles(to dir: String) async {
    await welcomeFilmReady()
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    func save(_ image: CGImage, _ name: String) {
        guard let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
    let scene = IntroScene()
    var stills: [CGImage] = []
    for n in 1...3 {
        BeachVideo.style = n
        let renderer = ImageRenderer(content: Stage(dots: false) { scene.filmFrame(at: 1.8 + 3.4 + 2.5) }
            .background(Color.white).environment(\.colorScheme, .light))
        renderer.scale = 2
        guard let image = renderer.cgImage else { continue }
        save(image, "style-\(n).png")
        stills.append(image)
        print("##### style \(n)")
        await SelfTest.pinOCR(saveTo: nil)
    }
    let sheet = HStack(spacing: 16) {
        ForEach(Array(stills.enumerated()), id: \.offset) { i, image in
            VStack(spacing: 8) {
                Text("\(i + 1)").font(.system(size: 22, weight: .bold)).foregroundStyle(.black)
                Image(decorative: image, scale: 2)
            }
        }
    }
    .padding(16).background(Color.white).environment(\.colorScheme, .light)
    let renderer = ImageRenderer(content: sheet)
    renderer.scale = 2
    if let image = renderer.cgImage { save(image, "style-compare.png") }
    BeachVideo.style = 1
}

/// For comparing looks of the bottom-right title: Copycrab --render-beach-refine DIR writes a 2x still of the film at
/// the beach notice for each serif variant (refine-a.png …) and the three labelled one above the other (refine-compare.png);
/// --render-beach-sleek DIR does the same for the sleek ones (sleek-1.png …, sleek-compare.png). Each title is read
/// like a pinch too.
@MainActor func renderBeachRefinements(to dir: String, sleek: Bool = false) async {
    await welcomeFilmReady()
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    func save(_ image: CGImage, _ name: String) {
        guard let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
    let variants: [(id: String, file: String, label: String)] = sleek
        ? [("sleek1", "sleek-1", "1 · Apple-style sans"), ("sleek2", "sleek-2", "2 · cinematic light"), ("sleek3", "sleek-3", "3 · refined serif")]
        : [("a", "refine-a", "a · italic, hairline"), ("b", "refine-b", "b · italic, air"), ("c", "refine-c", "c · upright, hairline")]
    let chosen = BeachVideo.magVariant
    let scene = IntroScene()
    var stills: [(String, CGImage)] = []
    BeachVideo.style = 1
    for v in variants {
        BeachVideo.magVariant = v.id
        let renderer = ImageRenderer(content: Stage(dots: false) { scene.filmFrame(at: 1.8 + 3.4 + 2.5) }
            .background(Color.white).environment(\.colorScheme, .light))
        renderer.scale = 2
        guard let image = renderer.cgImage else { continue }
        save(image, v.file + ".png")
        stills.append((v.label, image))
        print("##### variant \(v.id)")
        await SelfTest.pinOCR(saveTo: nil)
    }
    let sheet = VStack(spacing: 16) {
        ForEach(stills, id: \.0) { label, image in
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                Image(decorative: image, scale: 2)
            }
        }
    }
    .padding(16).background(Color.white).environment(\.colorScheme, .light)
    let renderer = ImageRenderer(content: sheet)
    renderer.scale = 2
    if let image = renderer.cgImage { save(image, sleek ? "sleek-compare.png" : "refine-compare.png") }
    BeachVideo.magVariant = chosen
}
