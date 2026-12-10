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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 500),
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
        // The middle of the picture, in screen points.
        let start = CGPoint(x: window.frame.midX, y: window.frame.maxY - 36 - 115)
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
        .frame(width: 520, height: 500)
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
        .padding(.bottom, 20)
        .padding(.top, 8)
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
    var tip: String? = nil
    var action: String? = nil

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

// MARK: Step 1: welcome, and what it can do

private struct IntroStep: View {
    var body: some View {
        StepLayout(title: "Welcome to Copycrab",
                   subtitle: "Pinch the text off anything on your screen.\nCrabby knows a table, a date, a link or code when it sees one.") {
            IntroScene()
        } controls: {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                Chip(symbol: "photo", text: "Photos & videos")
                Chip(symbol: "tablecells", text: "Tables")
                Chip(symbol: "list.bullet", text: "Lists")
                Chip(symbol: "calendar", text: "Dates to Calendar")
                Chip(symbol: "link", text: "Links & emails")
                Chip(symbol: "chevron.left.forwardslash.chevron.right", text: "Code")
                Chip(symbol: "qrcode", text: "QR codes")
                Chip(symbol: "lock.fill", text: "Private, on your Mac")
            }
            .frame(width: 472)
        }
    }

    private struct Chip: View {
        let symbol: String
        let text: String
        var body: some View {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .foregroundStyle(coral)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(text).foregroundStyle(.primary.opacity(0.7))
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(.primary.opacity(0.05)))
        }
    }
}

/// Rows of chips, each row centred.
private struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(Subviews.Element, CGSize)]] {
        var rows: [[(Subviews.Element, CGSize)]] = [[]]
        var x: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, !rows[rows.count - 1].isEmpty {
                rows.append([]); x = 0
            }
            rows[rows.count - 1].append((view, size))
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 440
        let rows = rows(subviews, width: width)
        let height = rows.map { $0.map(\.1.height).max() ?? 0 }.reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let rowWidth = row.map(\.1.width).reduce(0, +) + spacing * CGFloat(max(0, row.count - 1))
            var x = bounds.minX + (bounds.width - rowWidth) / 2
            let height = row.map(\.1.height).max() ?? 0
            for (view, size) in row {
                view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += height + lineSpacing
        }
    }
}

/// One pinch in the welcome film: what's in the little window, where Crabby drags, and what the notice says.
private struct Example {
    let content: AnyView
    let from: CGPoint
    let to: CGPoint
    let message: String
    var tip: String? = nil
    var action: String? = nil
}

/// The welcome film: Crabby says hi, then pinches a photo, a table, a date and some code in turn,
/// each with the notice it really gets. On a loop.
private struct IntroScene: View {
    @State private var appeared = Date.now
    private let origin = CGPoint(x: 86, y: 18)
    private let size = CGSize(width: 300, height: 140)
    private let hello = 1.8
    private let each = 3.8

    private var examples: [Example] {
        [
            Example(content: AnyView(PhotoSign()), from: CGPoint(x: 76, y: 50), to: CGPoint(x: 226, y: 108),
                    message: "Pinched 5 words", tip: "Read straight off a photo"),
            Example(content: AnyView(CrabTable()), from: CGPoint(x: 10, y: 27), to: CGPoint(x: 290, y: 126),
                    message: "Pinched a table", tip: "3 × 4 · pastes into cells"),
            Example(content: AnyView(Invite()), from: CGPoint(x: 10, y: 30), to: CGPoint(x: 250, y: 106),
                    message: "Pinched a date", action: "Add to Calendar"),
            Example(content: AnyView(CodeSnippet()), from: CGPoint(x: 10, y: 30), to: CGPoint(x: 280, y: 114),
                    message: "Pinched some code", tip: "4 lines of Swift"),
        ]
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: CrabCursor.reduceMotion)) { context in
            let elapsed = CrabCursor.reduceMotion ? hello + each + 2.4 : context.date.timeIntervalSince(appeared)
            frame(at: elapsed)
        }
        .onAppear { appeared = .now }
    }

    private func frame(at elapsed: Double) -> some View {
        let examples = examples
        let greeting = CGPoint(x: 214, y: 86)
        // Saying hi first.
        if elapsed < hello {
            let wave = Int(elapsed / 0.3) % 2 == 0
            return AnyView(ZStack(alignment: .topLeading) {
                CursorCrab(pose: CrabCursor.Pose(clawOpen: true, eyes: .happy, pawUp: wave, extra: .hi), tip: greeting, scale: 1.7)
                    .opacity(ease(elapsed / 0.3))
            }
            .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
        }
        let t = elapsed - hello
        let index = Int(t / each) % examples.count
        let local = t.truncatingRemainder(dividingBy: each)
        let example = examples[index]
        let previousEnd = t < each ? greeting : point(examples[(index + examples.count - 1) % examples.count].to)

        let shown = ease(local / 0.3) * (1 - ease((local - 3.4) / 0.35))
        let approach = ease((local - 0.15) / 0.55)
        let drag = ease((local - 0.8) / 0.9)
        let released = local >= 1.8
        let notice = ease((local - 1.9) / 0.3) * (1 - ease((local - 3.3) / 0.3))
        let start = point(example.from), end = point(example.to)
        let corner = lerp(start, end, drag)
        let tip = local < 0.8 ? lerp(previousEnd, start, approach) : corner
        let moving = (local > 0.15 && local < 0.7) || (local > 0.8 && local < 1.7)
        var pose = CrabCursor.Pose(clawOpen: !released, eyes: released ? .happy : local < 0.8 ? .look(dx: -1, dy: -1) : .look(dx: 1, dy: 1))
        pose.step = moving ? (Int(local * 10) % 2 == 0 ? 1 : 2) : 0

        return AnyView(ZStack(alignment: .topLeading) {
            MiniWindow(size: size) { example.content }
                .offset(x: origin.x, y: origin.y)
                .opacity(shown)

            if local > 0.8 && local < 3.5 {
                let rect = CGRect(x: min(start.x, corner.x), y: min(start.y, corner.y),
                                  width: abs(corner.x - start.x), height: abs(corner.y - start.y))
                Rectangle()
                    .fill(Color(white: 0.55, opacity: 0.28))
                    .overlay(Rectangle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .opacity(1 - ease((local - 3.1) / 0.3))
            }

            CursorCrab(pose: pose, tip: tip)

            MiniNotice(message: example.message, tip: example.tip, action: example.action)
                .frame(width: stageSize.width)
                .offset(y: 172 + (1 - notice) * 8)
                .opacity(notice)
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading))
    }

    private func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x, y: origin.y + p.y) }

    private struct PhotoSign: View {
        var body: some View {
            ZStack {
                LinearGradient(colors: [Color(red: 0.38, green: 0.67, blue: 0.78), Color(red: 0.12, green: 0.30, blue: 0.45)],
                               startPoint: .top, endPoint: .bottom)
                // A bit of sand and sea, so it reads as a photo.
                VStack {
                    Spacer()
                    Ellipse().fill(Color(red: 0.93, green: 0.84, blue: 0.66).opacity(0.9)).frame(width: 300, height: 60).offset(y: 34)
                }
                VStack(spacing: 2) {
                    Text("FRESH CRAB").font(.system(size: 19, weight: .heavy)).kerning(1)
                    Text("Open daily from 9 am").font(.system(size: 11, weight: .medium)).opacity(0.9)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .offset(y: -6)
            }
            .frame(width: 284, height: 110)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
    }

    private struct CrabTable: View {
        var body: some View {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
                GridRow { Text("Crab"); Text("Legs"); Text("Pace") }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow { Text("Hermit"); Text("10"); Text("Slow") }
                GridRow { Text("Fiddler"); Text("10"); Text("Quick") }
                GridRow { Text("Coconut"); Text("10"); Text("Steady") }
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
    }

    private struct Invite: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("Beach clean-up").font(.system(size: 14, weight: .semibold))
                Text("Saturday 14 June, 10 am").font(.system(size: 12))
                Text("Meet by the lifeguard hut. Gloves provided!")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
    }

    private struct CodeSnippet: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 3) {
                Text("func pinch(_ text: String) {")
                Text("    let tidy = text.trimmed()")
                Text("    clipboard.copy(tidy)")
                Text("}")
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.primary.opacity(0.8))
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
    }
}

// MARK: Step 2: Screen Recording

private struct PermissionStep: View {
    @ObservedObject var model: WelcomeModel

    var body: some View {
        StepLayout(title: model.canSee ? "Crabby can see!" : "Let Crabby see your screen",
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

/// A small System Settings window with the Copycrab switch. Crabby sits below it: pointing it out and fidgeting
/// while it's off, dancing once it's on.
private struct PermissionScene: View {
    let isOn: Bool
    @State private var pulse = false
    @State private var since = Date.now

    private let origin = CGPoint(x: 40, y: 18)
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

            TimelineView(.animation(minimumInterval: 1 / 30, paused: CrabCursor.reduceMotion)) { context in
                let t = CrabCursor.reduceMotion ? 0.5 : context.date.timeIntervalSince(since)
                ZStack(alignment: .topLeading) {
                    if isOn { sparkles(t) }
                    // The crab beside the window's corner, with something to say.
                    Bubble(text: isOn ? "I can see!" : "Flip this one!")
                        .fixedSize()
                        .frame(width: 140, alignment: .trailing)
                        .offset(x: 250, y: 190 - 14)
                    CursorCrab(pose: crab(t), tip: CGPoint(x: 400, y: isOn && hopping(t) ? 168 : 172), scale: 1.6)
                }
            }
            .id(isOn)
            .onChange(of: isOn) { _, _ in since = .now }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }

    private func hopping(_ t: Double) -> Bool { Int(t / 0.32) % 2 == 0 }

    /// Off: looks up at the switch tapping its feet, glances at you, blinks. On: a little dance.
    private func crab(_ t: Double) -> CrabCursor.Pose {
        if isOn {
            let beat = Int(t / 0.32)
            var pose = CrabCursor.Pose(clawOpen: beat % 2 == 0, eyes: .happy, pawUp: beat % 2 == 1)
            pose.lean = beat % 4 < 2 ? -1 : 1
            pose.step = beat % 2 + 1
            return pose
        }
        let cycle = t.truncatingRemainder(dividingBy: 4.2)
        var pose = CrabCursor.Pose(clawOpen: true, eyes: .look(dx: -1, dy: -1), mouth: .smile)
        if cycle > 0.4 && cycle < 1.4 { pose.step = Int(cycle / 0.18) % 2 + 1 }   // tap tap tap
        if cycle > 2.0 && cycle < 3.0 { pose.eyes = .look(dx: 0, dy: 0); pose.pawUp = true }   // looks at you, waves
        if cycle > 3.5 && cycle < 3.62 { pose.eyes = .blink }
        return pose
    }

    /// Three little stars popping in turn around the switch.
    private func sparkles(_ t: Double) -> some View {
        let spots = [CGPoint(x: 326, y: 84), CGPoint(x: 374, y: 90), CGPoint(x: 362, y: 122)]
        return ZStack(alignment: .topLeading) {
            ForEach(0..<3) { i in
                let phase = (t + Double(i) * 0.35).truncatingRemainder(dividingBy: 1.05) / 1.05
                Image(systemName: "sparkle")
                    .font(.system(size: [15, 11, 12][i], weight: .bold))
                    .foregroundStyle(i == 1 ? Color.yellow : coral)
                    .scaleEffect(sin(phase * .pi))
                    .opacity(sin(phase * .pi))
                    .offset(x: spots[i].x, y: spots[i].y)
            }
        }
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

/// A small speech bubble with its tail pointing right, at Crabby.
private struct Bubble: View {
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(shape.fill(Color(nsColor: .textBackgroundColor)))
            .overlay(shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
            .overlay(alignment: .trailing) {
                Triangle().fill(Color(nsColor: .textBackgroundColor))
                    .frame(width: 6, height: 9)
                    .offset(x: 5.5)
            }
            .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            .contentTransition(.opacity)
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: 0, y: rect.maxY))
            p.closeSubpath()
            return p
        }
    }
}

// MARK: Step 3: the shortcut, and a go

private struct TryItStep: View {
    @ObservedObject var model: WelcomeModel
    @ObservedObject private var shortcut = ShortcutStore.shared
    @State private var changing = false

    private var done: Bool { model.pinched != nil }

    private var subtitle: String {
        if model.missed && !done { return "No text in that box. Drag right over one of the cards." }
        if done { return "It’s on your clipboard. Try another card, or one of these tricks:" }
        return "Press \(shortcut.current.display) and drag over any card.\nCrabby treats each one differently."
    }

    var body: some View {
        StepLayout(title: done ? "Nicely pinched" : "Try a pinch", subtitle: subtitle) {
            TryScene()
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
                        ShortcutRecorder().frame(height: 32)
                    } else {
                        HStack(spacing: 5) {
                            ForEach(Array(keycaps.enumerated()), id: \.offset) { _, key in Keycap(key) }
                        }
                        .frame(height: 32)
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

/// A key on a keyboard: a light cap with a slightly deeper bottom edge.
private struct Keycap: View {
    let label: String
    init(_ label: String) { self.label = label }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Text(label)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.primary.opacity(0.85))
            .frame(minWidth: 32, minHeight: 30)
            .padding(.horizontal, label.count > 1 ? 8 : 0)
            .background {
                ZStack {
                    // The bottom edge, peeking out under the cap.
                    shape.fill(Color.primary.opacity(colorScheme == .dark ? 0.25 : 0.16)).offset(y: 1.5)
                    shape.fill(Color(nsColor: colorScheme == .dark ? .controlColor : .white))
                }
            }
    }
}

/// Four things to pinch, each a kind of catch: a date, a colour, a table and a link. Crabby waits by the side.
private struct TryScene: View {
    @State private var since = Date.now

    var body: some View {
        ZStack(alignment: .topLeading) {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Card {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Beach clean-up").font(.system(size: 13, weight: .semibold))
                            Text("Saturday 14 June, 10 am").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.75))
                        }
                    }
                    Card {
                        HStack(spacing: 10) {
                            Circle().fill(coral).frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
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
            .offset(x: 68, y: 16)

            // Crabby to the left, looking at the cards, bobbing gently.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: CrabCursor.reduceMotion)) { context in
                let t = CrabCursor.reduceMotion ? 0 : context.date.timeIntervalSince(since)
                let cycle = t.truncatingRemainder(dividingBy: 3.6)
                var pose = CrabCursor.Pose(clawOpen: !(cycle > 1.0 && cycle < 1.15 || cycle > 1.3 && cycle < 1.45), eyes: .look(dx: 1, dy: cycle < 1.8 ? -1 : 1))
                if cycle > 2.9 && cycle < 3.02 { pose.eyes = .blink }
                return CursorCrab(pose: pose, tip: CGPoint(x: 14, y: 96 + sin(t * 2.4) * 1.5), scale: 1.45)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
    }

    private struct Card<Content: View>: View {
        @ViewBuilder var content: Content
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            content
                .padding(.horizontal, 14)
                .frame(width: 184, height: 92, alignment: .leading)
                .background(shape.fill(Color(nsColor: .textBackgroundColor)))
                .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.07), radius: 10, y: 5)
                .shadow(color: .black.opacity(0.04), radius: 1, y: 0.5)
        }
    }
}
