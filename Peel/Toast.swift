import SwiftUI

/// A small floating HUD near the bottom of the screen, like "Copied".
@MainActor
enum Toast {
    private static var panel: NSPanel?

    /// A small button in the notice, e.g. "One-liner". `run` does it and returns the text to show instead.
    struct Action {
        let title: String
        let run: @MainActor () -> String
    }

    private static var model: ToastModel?

    /// Shows the notice straight away in a waiting state ("Snipping…"); the next `show` swaps its text
    /// in place, so the result arrives in the same notice instead of a new one popping up.
    /// What the notice's crab is wearing: the ninja mask for a secret pinch, the "1" pennant for a one-liner.
    struct Outfit: Equatable {
        var ninja = false
        var pennant = false
        /// Collect mode: the wicker basket hanging from the little claw.
        var basket = false
        /// How full the basket looks (see CrabCursor.Pose.basketFill).
        var basketFill = 0
    }

    static func showPending(_ message: String, outfit: Outfit = Outfit()) {
        show(message, crab: .snipping, outfit: outfit, pending: true)
    }

    /// `swatch`: a little colour chip before the tip, for a pinched hex colour.
    static func show(_ message: String, symbol: String = "", crab: ToastCrab? = nil, tip: String? = nil, action: Action? = nil,
                     swatch: NSColor? = nil, outfit: Outfit = Outfit()) {
        show(message, symbol: symbol, crab: crab, tip: tip, action: action, swatch: swatch, outfit: outfit, pending: false)
    }

    private static func show(_ message: String, symbol: String = "", crab: ToastCrab?, tip: String? = nil, action: Action? = nil,
                             swatch: NSColor? = nil, outfit: Outfit, pending: Bool) {
        // Dozing Crabby (no Screen Recording) carries the one thing you must do: it stays long enough to act on.
        let duration: Double = crab == .dozing ? 8 : message.count > 24 ? 5 : (action != nil || tip != nil) ? 3.5 : 2
        // A notice is waiting for this result: change it where it is.
        if let model, model.isPending, let panel, panel.isVisible {
            withAnimation(.snappy(duration: 0.28)) {
                model.message = message; model.symbol = symbol; model.crab = crab
                model.tip = tip; model.action = action; model.isPending = pending; model.outfit = outfit
                model.swatch = swatch
            }
            model.remaining = duration
            return
        }
        panel?.orderOut(nil)
        let newModel = ToastModel(message: message, symbol: symbol, crab: crab, tip: tip, action: action, isPending: pending)
        newModel.outfit = outfit
        newModel.swatch = swatch
        newModel.remaining = duration
        model = newModel

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A fixed, roomy, see-through window with the notice sitting at its bottom centre.
        // (Measuring the notice to size the window wasn't reliable: the window could grow
        // downwards afterwards and push the notice off the bottom of the screen.)
        let size = NSSize(width: 420, height: 150)   // also caps the notice at 380 pt wide
        let hover = ToastHover()
        let host = FirstClickHostingView(rootView: ToastView(model: newModel, hover: hover, animate: !reduceMotion)
            .frame(width: size.width, height: size.height, alignment: .bottom))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)

        let newPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false   // the view draws its own, softer shadow
        newPanel.level = .statusBar
        // Click-through, except while the pointer is over the notice itself (see below).
        newPanel.ignoresMouseEvents = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.contentView = host

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            // Bottom centre of the screen you're working on, clear of the Dock.
            // The notice itself ends up ~48 pt above the bottom (its view keeps 28 pt below it for the shadow).
            newPanel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 20))
        }

        newPanel.alphaValue = 0
        newPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.18
            newPanel.animator().alphaValue = 1
        }
        panel = newPanel

        // Stays up for a moment, and for as long as the pointer rests on it (then 1 s more).
        // (A waiting notice doesn't count down, for up to 15 s.)
        var waited = 0.0
        Task { @MainActor in
            let tick = 0.1
            while newModel.remaining > 0 {
                try? await Task.sleep(for: .seconds(tick))
                guard panel === newPanel else { return }
                // Where the notice is on screen (the view reports it in the window, top-left origin).
                let local = hover.frame
                let onScreen = NSRect(x: newPanel.frame.minX + local.minX, y: newPanel.frame.maxY - local.maxY,
                                      width: local.width, height: local.height)
                let inside = !local.isEmpty && onScreen.contains(NSEvent.mouseLocation)
                if hover.isHovered != inside { hover.isHovered = inside }
                // Only catches the mouse while hovered, so it never blocks clicks around it.
                newPanel.ignoresMouseEvents = !inside
                if newModel.isPending, waited < 15 { waited += tick; continue }
                newModel.remaining = inside ? max(newModel.remaining, 1) : newModel.remaining - tick
            }
            newPanel.ignoresMouseEvents = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0.1 : 0.3
                newPanel.animator().alphaValue = 0
                if !reduceMotion {
                    // Leaves with a small drop.
                    var origin = newPanel.frame.origin
                    origin.y -= 6
                    newPanel.animator().setFrameOrigin(origin)
                }
            } completionHandler: {
                newPanel.orderOut(nil)
            }
        }
    }
}

/// The notice's small text button: quiet at rest, a soft rounded background and full-strength text on hover,
/// a touch darker while pressed, with the pointing-hand cursor.
private struct NoticeButtonStyle: ButtonStyle {
    let animate: Bool

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, animate: animate)
    }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let animate: Bool
        @State private var hovered = false

        var body: some View {
            let fill = configuration.isPressed ? 0.18 : hovered ? 0.11 : 0.05
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hovered || configuration.isPressed ? .primary : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(fill)))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .animation(animate ? .easeInOut(duration: 0.12) : nil, value: hovered)
                .animation(animate ? .easeInOut(duration: 0.12) : nil, value: configuration.isPressed)
                .onHover { inside in
                    hovered = inside
                    if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
        }
    }
}

/// What the notice says. Changing it while the notice is up updates it in place.
@MainActor
final class ToastModel: ObservableObject {
    @Published var message: String
    @Published var symbol: String
    @Published var crab: ToastCrab?
    @Published var tip: String?
    @Published var action: Toast.Action?
    @Published var isPending: Bool
    @Published var outfit = Toast.Outfit()
    @Published var swatch: NSColor?
    var remaining: Double = 0

    init(message: String, symbol: String, crab: ToastCrab?, tip: String?, action: Toast.Action?, isPending: Bool) {
        self.message = message; self.symbol = symbol; self.crab = crab
        self.tip = tip; self.action = action; self.isPending = isPending
    }
}

/// Shared between the notice window and its view: where the notice sits, and whether the pointer is on it.
@MainActor
final class ToastHover: ObservableObject {
    @Published var isHovered = false
    var frame: CGRect = .zero
}

/// Lets the notice's button work on the first click, without making Copycrab the active app.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct ToastView: View {
    @ObservedObject var model: ToastModel
    @ObservedObject var hover: ToastHover
    let animate: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmation: String?
    @State private var landed = false
    @State private var bounce = false

    private var message: String { model.message }
    private var symbol: String { model.symbol }
    private var crab: ToastCrab? { model.crab }
    private var tip: String? { model.tip }
    private var action: Toast.Action? { model.action }

    /// "Copied" gets a blue symbol; other messages ("No text found") stay monochrome.
    private var isSuccess: Bool { symbol == "checkmark.circle.fill" || symbol == "list.bullet" }

    var body: some View {
        // A rounded rectangle with Apple's continuous (squircle) corners, not a full capsule.
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 9) {
            if let crab {
                ToastCrabView(kind: crab, animate: animate, hover: hover, outfit: model.outfit)
                    .padding(.vertical, -3)   // the crab is taller than the text; keep the pill slim
            } else {
                symbolView
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(confirmation ?? message)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(model.isPending ? .secondary : .primary)
                    .contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true)
                if let tip, confirmation == nil {
                    HStack(spacing: 5) {
                        if let swatch = model.swatch {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color(nsColor: swatch))
                                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(.primary.opacity(0.2), lineWidth: 0.5))
                                .frame(width: 11, height: 11)
                        }
                        Text(tip)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let action, confirmation == nil {
                Button(action.title) { withAnimation(.snappy) { confirmation = action.run() } }
                    .buttonStyle(NoticeButtonStyle(animate: animate))
                    .padding(.leading, 6)
                    .padding(.trailing, -8)
            }
        }
        .padding(.leading, crab == nil ? 14 : 10)
        .padding(.trailing, 20)
        .padding(.vertical, 12)
        // The same frosted material as macOS menus and popovers, following light and dark mode.
        .background(ActiveMaterial().clipShape(shape))
        // A touch brighter while the pointer rests on it (it stays up meanwhile).
        .background(GeometryReader { geometry in
            Color.clear
                .onAppear { hover.frame = geometry.frame(in: .global) }
                .onChange(of: geometry.frame(in: .global)) { _, frame in hover.frame = frame }
        })
        .overlay(shape.fill(Color.white.opacity(hover.isHovered ? 0.07 : 0)).allowsHitTesting(false))
        // A defined but faint edge, like macOS popovers: a soft inner line, plus a dark hairline outside
        // so the pill still separates from dark windows behind it.
        // In light mode a single hairline is enough; two lines there read as a thick grey border.
        // It sits just outside the pill, where the material can never cover part of it.
        .overlay(shape.strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.2 : 0), lineWidth: 1))
        .overlay(shape.inset(by: -0.5).strokeBorder(Color.black.opacity(colorScheme == .dark ? 0.3 : 0.15), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        // Landing: rises a little from below and settles with a soft spring.
        .offset(y: landed || !animate ? 0 : 14)
        .scaleEffect(landed || !animate ? 1 : 0.9, anchor: .bottom)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 28)   // room for the shadow and the rise
        .onAppear {
            if animate {
                withAnimation(.spring(duration: 0.38, bounce: 0.3)) { landed = true }
                // The symbol gives a little bounce just after the pill lands.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    bounce.toggle()
                }
            } else {
                landed = true
            }
        }
    }

    private var symbolView: some View {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                // A white tick on a solid blue disc; other symbols in plain grey.
                .symbolRenderingMode(symbol == "checkmark.circle.fill" ? .palette : .monochrome)
                .foregroundStyle(symbol == "checkmark.circle.fill" ? AnyShapeStyle(.white) : AnyShapeStyle(isSuccess ? Color(nsColor: .systemBlue) : .secondary),
                                 Color(nsColor: .systemBlue))
                .symbolEffect(.bounce, value: bounce)
    }
}

/// Which crab the notice shows instead of a symbol.
enum ToastCrab: Equatable {
    /// Happy: snaps its claw on the catch, then a random little reaction.
    case caught
    /// Empty claws and a sad face: there was nothing to read.
    case sad
    /// The easter egg: a claws-up shuffle.
    case dance
    /// Busy reading: eyes on the work, claw clicking.
    case snipping
    /// Can't see (no Screen Recording): sat down, eyes shut, z's drifting up.
    case dozing
}

/// The cursor's crab, in colour, as the notice's icon.
struct ToastCrabView: View {
    let kind: ToastCrab
    let animate: Bool
    @ObservedObject var hover: ToastHover
    var outfit = Toast.Outfit()
    @State private var frame = 0
    @State private var lift: CGFloat = 0
    @State private var tilt: Double = 0
    /// While set, replaces the resting pose: the catch snap, a reaction, or a glance while hovered.
    @State private var override: Pose?
    @State private var reacting = false

    private typealias Pose = CrabCursor.Pose

    /// The little moves a catch can end with. One is picked at random, never the same twice in a row.
    enum Reaction: CaseIterable { case wink, wiggle, doubleSnap, lookAndBack, puff, tapDance }
    private static var lastReaction: Reaction?

    private var restingPose: Pose {
        switch kind {
        case .caught: return Pose(eyes: .happy)   // happy, little claw resting at its side so it sits balanced
        case .sad: return Pose(clawOpen: false, eyes: .sad, mouth: .frown)
        case .dance:
            let even = frame % 2 == 0
            return Pose(clawOpen: even, eyes: .happy, step: even ? 1 : 2, pawUp: true, lean: even ? -1 : 1)
        case .snipping:
            return Pose(clawOpen: frame % 2 == 0, eyes: .focused(dx: 0, dy: 1))
        case .dozing:
            let z = frame % 4
            return Pose(eyes: .sleepy, mouth: .flat, extra: z == 0 ? .none : .zzz(z - 1), sitting: true)
        }
    }

    var body: some View {
        Image(nsImage: CrabCursor.badge(dressed(override ?? restingPose), height: 28))
            .rotationEffect(.degrees(tilt), anchor: .bottom)
            .offset(y: lift)
            .accessibilityHidden(true)
            .task(id: kind) {
                guard animate else { return }
                if kind == .dozing {
                    while !Task.isCancelled {
                        frame += 1
                        try? await Task.sleep(for: .milliseconds(550))
                    }
                    return
                }
                if kind == .snipping {
                    // Snip, snip… until the result arrives.
                    while !Task.isCancelled {
                        frame += 1
                        try? await Task.sleep(for: .milliseconds(140))
                    }
                    return
                }
                frame = 0
                try? await Task.sleep(for: .milliseconds(250))   // once the notice has landed
                switch kind {
                case .caught:
                    reacting = true
                    await snap()
                    try? await Task.sleep(for: .milliseconds(120))
                    await react(Self.pickReaction())
                    override = nil
                    reacting = false
                case .sad:
                    withAnimation(.easeInOut(duration: 0.4)) { lift = 2 }
                case .dance:
                    for i in 1...8 {
                        frame = i
                        withAnimation(.easeOut(duration: 0.1)) { lift = i % 2 == 0 ? 0 : -3 }
                        try? await Task.sleep(for: .milliseconds(150))
                    }
                    withAnimation(.spring(duration: 0.25)) { lift = 0 }
                case .snipping, .dozing: break
                }
            }
            // While the pointer rests on the notice, Crabby keeps an eye on it and blinks now and then.
            .task(id: hover.isHovered) {
                guard animate, kind == .caught || kind == .sad else { return }
                guard hover.isHovered else { if !reacting { override = nil }; return }
                let open = kind != .sad, mouth: CrabCursor.Mouth = kind == .sad ? .frown : .smile
                var untilBlink = Int.random(in: 12...24)   // in 150 ms ticks
                while !Task.isCancelled && hover.isHovered {
                    if !reacting {
                        untilBlink -= 1
                        if untilBlink <= 0 {
                            override = Pose(clawOpen: open, eyes: .blink, mouth: mouth)
                            untilBlink = Int.random(in: 12...24)
                        } else {
                            let look = gaze()
                            override = Pose(clawOpen: open, eyes: .look(dx: look.dx, dy: look.dy), mouth: mouth)
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
    }

    private func dressed(_ pose: Pose) -> Pose {
        var pose = pose
        pose.ninja = outfit.ninja
        pose.pennant = outfit.pennant
        pose.basket = outfit.basket
        pose.basketFill = outfit.basketFill
        return pose
    }

    /// The catch: the big claw clacks shut on your text, then opens again.
    private func snap() async {
        // Stays planted: only the claw and the eyes move, the crab itself never shifts.
        override = Pose(clawOpen: false, eyes: .wide)
        try? await Task.sleep(for: .milliseconds(130))
        override = Pose(eyes: .happy)
    }

    private static func pickReaction() -> Reaction {
        let pick = Reaction.allCases.filter { $0 != lastReaction }.randomElement() ?? .wink
        lastReaction = pick
        return pick
    }

    private func react(_ reaction: Reaction) async {
        func hold(_ pose: Pose, _ ms: Int) async { override = pose; try? await Task.sleep(for: .milliseconds(ms)) }
        switch reaction {
        case .tapDance:
            // A little tap dance on the spot: the feet shuffle, the body stays put.
            for i in 0..<8 { await hold(Pose(eyes: .happy, step: i % 2 == 0 ? 1 : 2), 105) }
            override = Pose(eyes: .happy)
        case .wink:
            await hold(Pose(eyes: .wink), 650)
        case .wiggle:
            // A happy shimmy side to side: one smooth rock on its feet, no pose swapping.
            override = Pose(eyes: .happy)
            for angle in [-7.0, 7, -5, 0] {
                withAnimation(.easeInOut(duration: 0.13)) { tilt = angle }
                try? await Task.sleep(for: .milliseconds(130))
            }
        case .doubleSnap:
            for _ in 0..<2 {
                await hold(Pose(clawOpen: false, eyes: .happy), 90)
                await hold(Pose(eyes: .happy), 110)
            }
        case .lookAndBack:
            // A glance at the text it just caught, then back at you.
            await hold(Pose(eyes: .look(dx: 1, dy: 0)), 450)
            await hold(Pose(eyes: .look(dx: 0, dy: 0)), 350)
            await hold(Pose(eyes: .blink), 110)
        case .puff:
            // Mouth open in delight: "look what I got".
            await hold(Pose(eyes: .happy, mouth: .open), 500)
        }
    }

    /// Which way to look so the eyes follow the pointer over the notice. The crab sits at the notice's
    /// leading edge, so the pointer is nearly always to its right; up or down follows the pointer's height.
    private func gaze() -> (dx: Int, dy: Int) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.contains(NSEvent.mouseLocation) }) else { return (1, 0) }
        let mouse = NSEvent.mouseLocation, f = window.frame
        let crabX = f.minX + 50, midY = f.midY + 6   // the pill sits above the window's shadow room
        let dx = mouse.x < crabX - 6 ? -1 : mouse.x > crabX + 6 ? 1 : 0
        let dy = mouse.y > midY + 8 ? -1 : mouse.y < midY - 8 ? 1 : 0
        return (dx, dy)
    }
}

/// The system's frosted material, kept in its active look although the toast window never is.
struct ActiveMaterial: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
