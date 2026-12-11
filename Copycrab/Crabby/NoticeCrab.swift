// Crabby artwork: © 2026 Thomas Bossee, all rights reserved. Not covered by the MIT licence (see LICENSE).
import SwiftUI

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
