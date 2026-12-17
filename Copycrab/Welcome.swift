import SwiftUI
import AppKit
import AVFoundation
import CoreImage
import ImageIO
import ServiceManagement

/// The welcome window: three short steps on first launch. What Copycrab does, letting it see the screen
/// (Screen Recording), and the shortcut with a card to try it on. While it isn't finished, the menu offers
/// "Finish setup…". It can always be opened again from Settings.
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

    /// Set once the welcome is actually finished (Done, or the window closed once Copycrab can see the screen).
    /// Not when the window merely opens: closing it early should bring the tour back next launch.
    private static let seenKey = "welcomeSeen"
    /// Set while the person is off in System Settings: if Copycrab is restarted for the permission to take,
    /// the welcome opens again where they left off.
    private static let resumeKey = "welcomeResumeStep"
    /// Set from the first launch until the welcome is finished (Done, or closed once Copycrab can see the screen).
    /// The menu reads this for "Finish setup…". Belt and braces for the resume note: however Copycrab gets
    /// restarted, the welcome comes back. Never set for people who finished the welcome before it existed.
    nonisolated static let unfinishedKey = "welcomeUnfinished"

    /// The window's number while it's open, so the screen capture can include it (Copycrab's own windows are
    /// otherwise left out) and the try-it card can be pinched.
    static var windowNumber: Int? { window?.isVisible == true ? window?.windowNumber : nil }

    /// At launch: the first time ever, coming back from a restart for the permission, or the welcome was
    /// closed before it was finished.
    static func showIfNeeded() {
        let defaults = UserDefaults.standard
        if let step = defaults.object(forKey: resumeKey) as? Int {
            show(step: step, afterRestart: true)
        } else if defaults.bool(forKey: unfinishedKey) {
            // Started and not finished, so closing the window early doesn't hide the tour.
            // Screen Recording on: "You're all set" (a restart that lost the resume note lands here too).
            // Still off: the permission step if an older build already set welcomeSeen on open,
            // otherwise the tour from the beginning.
            let canSee = CGPreflightScreenCaptureAccess()
            let step = canSee || defaults.bool(forKey: seenKey) ? 1 : 0
            show(step: step, afterRestart: canSee)
        } else if !defaults.bool(forKey: seenKey) {
            defaults.set(true, forKey: unfinishedKey)
            show(step: 0)
        }
    }

    /// `afterRestart`: Copycrab was just relaunched (by macOS's "Quit & Reopen" after the Screen Recording
    /// switch, as a rule), so it starts in the background with System Settings still in front.
    static func show(step: Int = 0, afterRestart: Bool = false) {
        // Seen means finished, not opened. Closing early leaves welcomeSeen unset, so the next launch
        // (or "Finish setup…" in the menu) can bring the tour back.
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
        UserDefaults.standard.set(true, forKey: seenKey)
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
        // Closed once Copycrab can see the screen: they're through, don't bring it back.
        // Closing earlier doesn't count as finishing, so an unfinished tour can come back.
        if couldSee {
            UserDefaults.standard.set(true, forKey: seenKey)
            UserDefaults.standard.removeObject(forKey: unfinishedKey)
        }
    }

    /// The menu's "Finish setup…", until the tour is finished. Brings the open window forward, or opens
    /// the same step the next launch would, without the after-restart confetti.
    static func resume() {
        if let window, model != nil {
            bringToFront(window)
            return
        }
        let defaults = UserDefaults.standard
        let canSee = CGPreflightScreenCaptureAccess()
        show(step: canSee || defaults.bool(forKey: seenKey) ? 1 : 0)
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
                // The last step's Skip leaves the tour. This one only moves on from the permission step.
                Button("Skip for now") { model.go(to: 2) }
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
    /// The thing, this many seconds after it began to fade in (only the crab stream changes with time, so it's
    /// already moving as it appears, never a still first frame).
    let object: (_ shownFor: Double) -> AnyView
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

/// The welcome film: Crabby says hi, then pinches a link off a shared screen in a video call, a date on a poster,
/// the song off a crab's live stream, a QR code, some code and, last, a table, each with the notice it really gets.
/// On a loop.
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
            Example(object: { _ in AnyView(Poster()) }, origin: Self.at(Poster.size), from: CGPoint(x: 23, y: 53), to: CGPoint(x: 86, y: 65),
                    message: "Caught a date", tip: Self.partyTime, action: "Add to Calendar", reaction: .dance),
            Example(object: { AnyView(DanceVideo(time: $0)) }, origin: Self.at(DanceVideo.size),
                    // Bottom-left to top-right round the now-playing card's two lines: Crabby ends at the box's
                    // top-right corner, clear of the text. It's plain text, so the notice counts the words.
                    from: CGPoint(x: DanceVideo.tagBox.minX, y: DanceVideo.tagBox.maxY),
                    to: CGPoint(x: DanceVideo.tagBox.maxX, y: DanceVideo.tagBox.minY),
                    message: DanceVideo.notice, action: DanceVideo.noticeAction, reaction: .dance),
            Example(object: { _ in AnyView(TidePoster()) }, origin: Self.at(TidePoster.size), from: CGPoint(x: 8, y: 8), to: CGPoint(x: 104, y: 104),
                    message: "Caught a QR code", tip: "example.com", action: "Open", reaction: .whoa),
            Example(object: { _ in AnyView(CodeEditor()) }, origin: Self.at(CodeEditor.size), from: CGPoint(x: 30, y: 30), to: CGPoint(x: 260, y: 104),
                    message: "Pinched a snippet", tip: "4 lines of Swift", reaction: .nod),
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
        .task { await DanceVideo.Frames.shared.load() }
        .onDisappear { DanceVideo.Frames.shared.drop() }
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
                    first.object(elapsed - hello + Self.arrivalLead)
                        .offset(x: first.origin.x, y: first.origin.y + Self.rise(arriving, from: 6))
                        .opacity(arriving)
                }
                CursorCrab(pose: CrabCursor.Pose(clawOpen: true, eyes: settle > 0.5 ? .look(dx: -1, dy: -1) : .happy,
                                                 pawUp: wave && settle == 0, extra: settle > 0.3 ? .none : .hi),
                           tip: greeting, scale: 1.7)
                    .opacity(ease(elapsed / 0.3))
            }
            .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
        }
        let (lap, local) = Self.phase(elapsed - hello, each: each)
        let index = lap % examples.count
        let example = examples[index]
        let before = examples[(index + examples.count - 1) % examples.count]
        let first = lap == 0
        let previousEnd = first ? greeting : point(before.to, in: before)

        let arrived = first ? Self.arrival(local) : ease(local / 0.3)
        let shown = arrived * (1 - ease((local - 3.05) / 0.35))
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
            // The first example of the first lap starts fading in during the hello; the others at their own 0.
            example.object(first ? local + Self.arrivalLead : local)
                .offset(x: example.origin.x, y: example.origin.y + Self.rise(arrived, from: first ? 6 : 4))
                .opacity(shown)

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

            CursorCrab(pose: pose, tip: tip, scale: Self.crabScale(first: first, local: local, approach: approach))
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
    }

    /// Which example of which lap `t` seconds after the hello falls in, and how far into it. The lap and the time
    /// into it come from one division, so they always agree: taking them separately (`Int(t / each)` and
    /// `t.truncatingRemainder(dividingBy: each)`) could, a hair before a boundary, round the lap up to the next
    /// example while the remainder still said "the very end", and for that one frame Crabby stood on the next
    /// example's last corner (12.0 s, stream to QR code, and 22.2 s, table back to the call).
    static func phase(_ t: Double, each: Double) -> (lap: Int, local: Double) {
        var lap = Int((max(t, 0) / each).rounded(.down))
        var local = max(t, 0) - Double(lap) * each
        if local < 0 { lap -= 1; local += each } else if local >= each { lap += 1; local -= each }
        return (max(lap, 0), min(max(local, 0), each))
    }

    private static func crabScale(first: Bool, local: Double, approach: Double) -> CGFloat {
        first && local < 0.7 ? 1.7 - 0.35 * approach : 1.35
    }

    /// Where Crabby's claw tip is, and how big he's drawn, at `elapsed` into the film: the same sums `frame` uses,
    /// for `--film-handoff-test`. (A dance or a lean only changes his picture, and is over by 2.8 s, before any hand-off.)
    func crabTip(at elapsed: Double) -> (tip: CGPoint, scale: CGFloat) {
        let greeting = CGPoint(x: 214, y: 86)
        if elapsed < hello { return (greeting, 1.7) }
        let examples = examples
        let (lap, local) = Self.phase(elapsed - hello, each: each)
        let index = lap % examples.count
        let example = examples[index], before = examples[(index + examples.count - 1) % examples.count]
        let first = lap == 0
        let previousEnd = first ? greeting : point(before.to, in: before)
        let approach = first ? ease(local / 0.7) : ease((local - 0.1) / 0.5)
        let start = point(example.from, in: example), end = point(example.to, in: example)
        let tip = local < 0.7 ? lerp(previousEnd, start, approach) : lerp(start, end, ease((local - 0.7) / 0.8))
        return (tip, Self.crabScale(first: first, local: local, approach: approach))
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

    /// How far below its place an arriving object still is: it rises the last few points as it fades in, in steps
    /// of half a point so it's always on whole pixels. It used to grow from 97% instead, but text drawn scaled sits
    /// a pixel lower than at full size, so every title and label hopped up the moment its object settled.
    private static func rise(_ arrived: Double, from distance: CGFloat) -> CGFloat {
        ((1 - min(max(arrived, 0), 1)) * distance * 2).rounded() / 2
    }

    /// How far the first object has faded in, from 0.6 s before the hello ends (t is time since it ended).
    private static func arrival(_ t: Double) -> Double { ease((t + arrivalLead) / 0.9) }
    private static let arrivalLead = 0.6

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

/// A live stream: a shore crab dancing on the sand (an AI-made clip of Thomas's), with the little overlays a streamer
/// puts on, a LIVE badge with a viewer count top-left and a "now playing" card bottom-right. Crabby pinches the song.
/// It sits in a player window exactly the size of the video call's, with the same title bar; the clip fills the
/// picture below the bar (cropped, never letterboxed). The picture is driven by the film's clock, not by a player,
/// so the live window, a held frame and the rendered film all show the same frame: the clip is cut into stills once
/// (see Frames) and the right one is shown.
private struct DanceVideo: View {
    static let size = VideoCall.size
    static let titleBar: CGFloat = 22
    /// The picture, below the title bar.
    static let video = CGSize(width: size.width, height: size.height - titleBar)
    /// The clip is 16:9, so filling the picture crops some sea and sand. The crab is big in it and dances about, so
    /// the picture shows the clip's upper-middle: measured over every frame shown, the tips of its highest claws stay
    /// some 15 pt under the title bar, its feet some 3 pt above the window's edge, and its claws below and right of
    /// the LIVE badges. The now-playing card may sit over its legs, as on a real stream.
    private static let clipAspect: CGFloat = 16 / 9
    private static let clipHeight = video.width / clipAspect
    /// How far down the clip the picture starts, in points (the clip is 152 tall, the picture 104).
    private static let clipTop: CGFloat = 20

    static let song = "Sidestep Shuffle", artist = "The Pinchers", note = "♪"
    /// What a real pinch of the two lines gets (see `--song-ocr-test`): plain text, so the word count, with a fixed
    /// verb, and, as it's two lines, the offer to make them one.
    static let notice = "Nabbed 4 words"
    static let noticeAction: String? = "One line"

    private static let songFont = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
    private static let artistFont = NSFont.systemFont(ofSize: 8.5)
    private static let noteFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    private static func measure(_ s: String, _ font: NSFont) -> CGSize {
        let size = (s as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }
    private static let songSize = measure(song, songFont), artistSize = measure(artist, artistFont)
    private static let noteSize = measure(note, noteFont)
    /// Between the note and the two lines, and between the lines.
    private static let noteGap: CGFloat = 6, lineGap: CGFloat = -1
    /// The card's padding round what it holds, and its inset from the picture's bottom-right corner.
    private static let padX: CGFloat = 7, padY: CGFloat = 3.5, inset: CGFloat = 6

    /// The card's two lines, in window points.
    static let tagText: CGRect = {
        let width = max(songSize.width, artistSize.width)
        let height = songSize.height + lineGap + artistSize.height
        return CGRect(x: size.width - inset - padX - width, y: size.height - inset - padY - height, width: width, height: height)
    }()
    /// The ♪ in front of the two lines, in window points, centred on them.
    private static let noteBox = CGRect(x: tagText.minX - noteGap - noteSize.width, y: tagText.midY - noteSize.height / 2,
                                        width: noteSize.width, height: noteSize.height)
    /// Crabby's box hugs the two lines, inside the card's edge, and leaves the ♪ out; he ends at its top-right corner.
    /// A little more box on the right, out to the card's edge, keeps the song's last letter clear of his open claw.
    static let tagBox: CGRect = {
        var box = tagText.insetBy(dx: -3, dy: -2)
        box.size.width += padX - 3
        return box
    }()

    /// Seconds since the stream began to fade in; the clip plays from then.
    let time: Double
    private var frames = Frames.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 5) {
                    ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.16)).frame(width: 7, height: 7) }
                    Spacer()
                }
                Text(verbatim: "Clawsome Party · Live").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .frame(height: Self.titleBar)
            ZStack(alignment: .topLeading) {
                Color(red: 0.62, green: 0.58, blue: 0.52)
                if let frame = frames.frame(at: time) {
                    Image(decorative: frame, scale: 2)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.video.width, height: Self.clipHeight)
                        .offset(y: (Self.clipHeight - Self.video.height) / 2 - Self.clipTop)
                        .frame(width: Self.video.width, height: Self.video.height)
                }
                live.padding(6)
            }
            .frame(width: Self.video.width, height: Self.video.height)
            .clipped()
        }
        .overlay(alignment: .topLeading) { nowPlaying }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.13))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        .objectShadow()
    }

    /// The red LIVE badge and the viewer count beside it, kept narrow so the crab's left claw passes clear of them.
    private var live: some View {
        HStack(spacing: 4) {
            Text(verbatim: "LIVE").font(.system(size: 8, weight: .bold)).tracking(0.6)
                .foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(red: 0.89, green: 0.16, blue: 0.20)))
            Text(verbatim: "1.2k").font(.system(size: 8, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.black.opacity(0.45)))
        }
    }

    /// The now-playing card: the ♪, then the song over its artist, on a dark card, dense enough that the text stays
    /// crisp when the crab's legs dance behind it.
    private var nowPlaying: some View {
        HStack(spacing: Self.noteGap) {
            Text(verbatim: Self.note).font(Font(Self.noteFont)).foregroundStyle(.white.opacity(0.9))
                .frame(width: Self.noteSize.width)
            VStack(alignment: .leading, spacing: Self.lineGap) {
                Text(verbatim: Self.song).font(Font(Self.songFont)).foregroundStyle(.white)
                Text(verbatim: Self.artist).font(Font(Self.artistFont)).foregroundStyle(.white.opacity(0.75))
            }
            .fixedSize()
            .frame(width: Self.tagText.width, height: Self.tagText.height, alignment: .leading)
        }
        .padding(.horizontal, Self.padX).padding(.vertical, Self.padY)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(white: 0.06).opacity(0.68)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .offset(x: Self.noteBox.minX - Self.padX, y: Self.tagText.minY - Self.padY)
    }

    /// The clip as stills, 30 a second at 2× the view, made once when the welcome film starts and let go when
    /// it closes (about 100 frames, some 65 MB). Only the part an example shows is cut.
    @MainActor @Observable
    final class Frames {
        static let shared = Frames()
        private static let fps = 30.0
        private static let shown = 3.4
        /// The clip's first frame is all but the same as its second, so the picture starts on the second: the crab
        /// is mid-step from the first frame you see.
        nonisolated private static let start = 1.0 / 24

        private(set) var images: [CGImage] = []
        private var loading: Task<Void, Never>?

        func frame(at t: Double) -> CGImage? {
            guard !images.isEmpty else { return nil }
            return images[min(max(Int((t * Self.fps).rounded(.down)), 0), images.count - 1)]
        }

        func load() async {
            if !images.isEmpty { return }
            if let loading { return await loading.value }
            let count = Int((Self.shown * Self.fps).rounded(.up))
            // Fills the picture's width at 2×; the height past the picture is cropped when shown.
            let size = CGSize(width: DanceVideo.video.width * 2, height: DanceVideo.video.width * 2 * 9 / 16)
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
            guard let url = Bundle.main.url(forResource: "welcome-crab", withExtension: "mp4") else { return [] }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = size
            var images: [CGImage] = []
            for i in 0..<count {
                if Task.isCancelled { return [] }
                guard let (image, _) = try? await generator.image(at: CMTime(seconds: start + Double(i) / fps, preferredTimescale: 2400)) else { break }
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
                        HStack(spacing: 4) {
                            Text("Still off?").foregroundStyle(.tertiary)
                            Button("Open Settings") { model.openSystemSettings() }
                                .buttonStyle(.link)
                            Text("·").foregroundStyle(.quaternary)
                            Text("Switched on?").foregroundStyle(.tertiary)
                            Button("Quit & Reopen") { Welcome.relaunch() }
                                .buttonStyle(.link)
                        }
                    }
                    .font(.system(size: 11.5))
                } else {
                    VStack(spacing: 6) {
                        Label("It only ever looks inside the box you drag.", systemImage: "rectangle.dashed")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .labelStyle(QuietLabel())
                        Text("If macOS asks to quit and reopen, the tour resumes right here.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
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
    /// Looks for the shortcut's keys held by the person: the demo waits while they are (they're on it).
    private let heldCheck = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var done: Bool { model.pinched != nil }
    /// The "here's how" rounds: until the shortcut's been pressed (and only when a pinch can work).
    private var showingHow: Bool { !model.pressedShortcut && !done && model.canSee }

    private var subtitle: String {
        if model.missed && !done { return "No text in that box. Drag right over one of the cards." }
        if done { return "It’s on your clipboard. Try another card, or one of these tricks:" }
        return "Press your shortcut, then drag over any card.\nCrabby treats each one differently."
    }

    var body: some View {
        content
            .onReceive(heldCheck) { _ in
                let modifiers: NSEvent.ModifierFlags = [.shift, .command, .option, .control]
                if showingHow && !NSEvent.modifierFlags.intersection(modifiers).isEmpty { since = .now }
            }
    }

    private var content: some View {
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
                    // Pressed, the key sits closer to the desk: its shadow pulls in, tighter and fainter.
                    .shadow(color: .black.opacity((dark ? 0.45 : 0.1) * (pressed ? 0.6 : 1)),
                            radius: pressed ? 1 : 2, y: pressed ? depth * 0.5 : depth + 1)
            }
            .padding(.bottom, depth)
            .animation(.easeOut(duration: 0.07), value: pressed)
    }
}

/// Four things to pinch, each a kind of catch: a date, a colour, a table and a link.
/// The try-it step's "here's how", in rounds: the shortcut's keys press down one after another as if played,
/// then a ghost Crabby drags a box over the first card. The first round starts a moment after the step shows;
/// three rounds come close together, then they space out, a reminder rather than a nag. Holding the shortcut's
/// keys yourself holds it off: the rounds start again from the beginning a moment after you let go.
private enum TryDemo {
    static let delay = 2.0
    /// The keys take this long; Crabby pops in the moment they come up, as the real shortcut brings it.
    static let keys = 0.9
    static let cycle = 5.6
    private static let quickRounds = 3.0
    private static let slowCycle = 11.0

    /// Seconds into the current round, or nil before the first.
    static func round(_ elapsed: Double) -> Double? {
        guard elapsed >= delay else { return nil }
        let t = elapsed - delay
        let quick = quickRounds * cycle
        return t < quick ? t.truncatingRemainder(dividingBy: cycle) : (t - quick).truncatingRemainder(dividingBy: slowCycle)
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
                    // Text inside a picture, the thing a normal copy can't do: "Swim for Health", a WPA poster for
                    // Cleveland's Division of Health (1940), cropped to its lettering. Public domain, Library of Congress:
                    // commons.wikimedia.org/wiki/File:Swim_for_health_in_safe_and_pure_pools_LCCN98518824.tif
                    // Its clean capitals read right on a normal pinch at both 1x and 2x (tested through the real reader).
                    Card(bleed: true) {
                        Image("SwimForHealth")
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 192, height: 76)
                            .accessibilityLabel("Poster: Swim for health")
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
            // 0–0.12 Crabby pops in, 0.35–0.6 claw closes, 0.6–1.6 drag, 1.6–2.3 hold, 2.3–2.7 fade, then rest.
            let opacity = c < 0.12 ? max(0, c / 0.12) : c < 2.3 ? 1 : max(0, 1 - (c - 2.3) / 0.4)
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
        /// A picture fills the card edge to edge.
        var bleed = false
        @ViewBuilder var content: Content
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            content
                .padding(.leading, bleed ? 0 : 20)
                .padding(.trailing, bleed ? 0 : 16)
                .frame(width: 192, height: 76, alignment: .leading)
                .background(shape.fill(Color(nsColor: .textBackgroundColor)))
                .clipShape(shape)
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

/// Cuts the crab stream into stills before the film is rendered offline (the live film does this on appear).
@MainActor func welcomeFilmReady() async { await DanceVideo.Frames.shared.load() }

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

/// `Copycrab --film-handoff-test`: at every hand-off in the welcome film (the hello to the first catch, each catch to the
/// next, the table back round to the call, and the README GIF's last frame back to its first) Crabby's claw tip and size
/// on the frame before must match the frame after, within 0.5 pt. Also walks every frame of three laps at 30 and 60 fps
/// and reports the biggest step he takes between two frames. Prints each, then quits (exit 1 if any fail).
@MainActor func filmHandoffTest() -> Never {
    let scene = IntroScene()
    let hello = scene.helloLength, each = scene.eachLength, count = scene.exampleCount
    var failed = 0
    func check(_ name: String, _ a: Double, _ b: Double) {
        let x = scene.crabTip(at: a), y = scene.crabTip(at: b)
        let d = hypot(x.tip.x - y.tip.x, x.tip.y - y.tip.y), ds = abs(x.scale - y.scale)
        let ok = d <= 0.5 && ds <= 0.01
        if !ok { failed += 1 }
        print("\(ok ? "ok  " : "FAIL") \(name.padding(toLength: 34, withPad: " ", startingAt: 0)) " +
              String(format: "(%.1f, %.1f) ×%.2f → (%.1f, %.1f) ×%.2f  off by %.2f pt", x.tip.x, x.tip.y, x.scale, y.tip.x, y.tip.y, y.scale, d))
    }
    let names = scene.exampleNames
    for fps in [30.0, 60.0] {
        print("— \(Int(fps)) fps, the frames either side of each hand-off —")
        let frame = { (t: Double) in (t * fps).rounded(.down) }
        // The last frame before the boundary and the first one on or after it, as the film's own frame times give them.
        func around(_ boundary: Double) -> (Double, Double) {
            var n = frame(boundary)
            if n / fps >= boundary { n -= 1 }
            return (n / fps, (n + 1) / fps)
        }
        let (a, b) = around(hello)
        check("hello → \(names[0])", a, b)
        for lap in 0..<2 {
            for i in 0..<count {
                let boundary = hello + Double(lap * count + i + 1) * each
                let (a, b) = around(boundary)
                check("lap \(lap + 1): \(names[i]) → \(names[(i + 1) % count])", a, b)
            }
        }
        // The README GIF (--render-film DIR \(Int(fps)) --no-hello): its last frame, then round to its first.
        let start = scene.filmLength + 0.01, frames = Int(((scene.filmLength - hello) * fps).rounded())
        check("GIF loop: last frame → first", start + Double(frames - 1) / fps, start)
        var biggest = 0.0, at = 0.0
        var last = scene.crabTip(at: 0).tip
        for n in 1..<Int((hello + 3 * Double(count) * each) * fps) {
            let t = Double(n) / fps, tip = scene.crabTip(at: t).tip
            let d = hypot(tip.x - last.x, tip.y - last.y)
            if d > biggest { biggest = d; at = t }
            last = tip
        }
        print(String(format: "     biggest step between two frames: %.1f pt at %.3f s", biggest, at))
    }
    print(failed == 0 ? "all hand-offs match" : "\(failed) hand-off(s) jump")
    exit(failed == 0 ? 0 : 1)
}

private extension IntroScene {
    var eachLength: Double { each }
    var exampleCount: Int { examples.count }
    var exampleNames: [String] { ["call", "poster", "stream", "QR", "code", "table"] }
    /// The hello plus every example once; after this the film loops back to the first example.
    var filmLength: Double { hello + each * Double(examples.count) }
    var helloLength: Double { hello }
    func filmFrame(at t: Double) -> some View { frame(at: t) }
}

/// For checking the film's notice against a real pinch: the crab stream with its now-playing card drawn on it, the
/// way the screen shows it, as a picture at `scale` (1 or 2). `tight` crops to Crabby's box around the card's text,
/// otherwise the whole picture. Used by `--song-ocr-test`.
@MainActor func songTagImage(scale: CGFloat, tight: Bool) async -> CGImage? {
    await DanceVideo.titleImage(scale: scale, tight: tight)
}

extension DanceVideo {
    /// The picture as the screen shows it (the real view, overlays and all, at 2.5 s into the clip), cropped.
    @MainActor static func titleImage(scale: CGFloat, tight: Bool) async -> CGImage? {
        await Frames.shared.load()
        let renderer = ImageRenderer(content: DanceVideo(time: 2.5).environment(\.colorScheme, .light))
        renderer.scale = scale
        guard let whole = renderer.cgImage else { return nil }
        // Window points; the picture starts below the title bar.
        let area = tight ? tagBox : CGRect(x: 0, y: titleBar, width: video.width, height: video.height)
        return whole.cropping(to: CGRect(x: area.minX * scale, y: area.minY * scale,
                                         width: area.width * scale, height: area.height * scale).integral)
    }
}
