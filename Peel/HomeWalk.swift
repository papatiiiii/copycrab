import SwiftUI
import AppKit

/// After the welcome: Crabby scuttles from the window up to the menu bar icon, waves and says "Find me up here!",
/// then hops into the icon. Shows new people where Copycrab lives, since there's no Dock icon.
@MainActor
enum HomeWalk {
    private static var panel: NSPanel?

    /// The crab's size once home; it starts the size of the crab in the welcome window's notice.
    private static let crabHeight: CGFloat = 52
    private static let startScale: CGFloat = 1
    /// The panel travels with the crab: the bubble on the left, the crab on the right.
    private static let size = NSSize(width: 300, height: 120)
    private static let crabCentre = CGPoint(x: 245, y: 60)   // from the panel's bottom-left

    /// `start`: the crab's centre on screen, in AppKit points.
    static func run(from start: CGPoint) {
        panel?.orderOut(nil)
        let target = homePoint()
        let model = HomeWalkModel()
        model.scale = startScale

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: HomeWalkView(model: model, crabHeight: crabHeight, crabCentre: crabCentre))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        self.panel = panel

        func place(_ point: CGPoint) {
            panel.setFrameOrigin(NSPoint(x: point.x - crabCentre.x, y: point.y - crabCentre.y))
        }

        Task { @MainActor in
            if CrabCursor.reduceMotion {
                // No walk: Crabby simply appears under the icon.
                model.scale = 1
                place(target)
                panel.orderFrontRegardless()
            } else {
                place(start)
                panel.orderFrontRegardless()
                // Scuttle: sideways steps while gliding up to the icon, shrinking to menu bar size.
                let duration = 1.5
                let began = Date.now
                var frame = 0
                while true {
                    let t = min(1, Date.now.timeIntervalSince(began) / duration)
                    let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
                    let bob = abs(sin(t * .pi * 9)) * 3 * (1 - t)
                    place(CGPoint(x: start.x + (target.x - start.x) * eased,
                                  y: start.y + (target.y - start.y) * eased + bob))
                    model.scale = startScale + (1 - startScale) * eased
                    frame += 1
                    if frame % 5 == 0 { model.pose.step = model.pose.step == 1 ? 2 : 1 }
                    if t >= 1 { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            // Home: a wave and a word.
            model.pose = CrabCursor.Pose(clawOpen: true, eyes: .happy, pawUp: true)
            withAnimation(.spring(duration: 0.4, bounce: 0.4)) { model.bubble = true }
            try? await Task.sleep(for: .seconds(2.4))
            model.pose = CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1))
            withAnimation(.easeOut(duration: 0.2)) { model.bubble = false }
            try? await Task.sleep(for: .milliseconds(250))
            // A little hop up into the icon.
            withAnimation(.easeIn(duration: 0.3)) {
                model.scale = 0.35
                model.lift = 26
                model.opacity = 0
            }
            try? await Task.sleep(for: .milliseconds(350))
            panel.orderOut(nil)
            if self.panel === panel { self.panel = nil }
        }
    }

    /// Just under Copycrab's menu bar icon. If it can't be found (hidden behind the notch, say),
    /// under the top-right corner of the main screen.
    private static func homePoint() -> CGPoint {
        let below = crabHeight / 2 + 8
        if let icon = NSApp.windows.first(where: { $0.className.contains("NSStatusBarWindow") && $0.isVisible })?.frame,
           icon.width > 0 {
            return CGPoint(x: icon.midX, y: icon.minY - below)
        }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        return CGPoint(x: screen.maxX - 120, y: screen.maxY - below)
    }
}

@MainActor
final class HomeWalkModel: ObservableObject {
    @Published var pose = CrabCursor.Pose(clawOpen: true, eyes: .look(dx: 1, dy: -1), step: 1)
    @Published var scale: CGFloat = 1
    @Published var bubble = false
    @Published var lift: CGFloat = 0
    @Published var opacity: Double = 1
}

private struct HomeWalkView: View {
    @ObservedObject var model: HomeWalkModel
    let crabHeight: CGFloat
    let crabCentre: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            if model.bubble {
                SpeechBubble()
                    .frame(width: crabCentre.x - crabHeight / 2 - 1, height: 120, alignment: .trailing)
                    .offset(y: 120 - 2 * crabCentre.y - 4)
                    .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            Image(nsImage: CrabCursor.badge(model.pose, height: crabHeight))
                .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                .scaleEffect(model.scale)
                .offset(y: -model.lift)
                .opacity(model.opacity)
                .position(x: crabCentre.x, y: 120 - crabCentre.y)
        }
        .frame(width: 300, height: 120)
    }
}

/// "Find me up here!" in a rounded bubble whose tail grows out of its right side towards the crab:
/// one outline, one fill, so the tail is part of the bubble rather than stuck on.
private struct SpeechBubble: View {
    @Environment(\.colorScheme) private var colorScheme
    static let tail: CGFloat = 8

    var body: some View {
        let dark = colorScheme == .dark
        let shape = BubbleShape(tail: Self.tail)
        Text("Find me up here!")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .padding(.leading, 14)
            .padding(.trailing, 14 + Self.tail)
            .padding(.vertical, 9)
            .background(shape.fill(dark ? Color(white: 0.25) : .white))
            .overlay(shape.stroke(.primary.opacity(dark ? 0.08 : 0.06), lineWidth: 1))
            .shadow(color: .black.opacity(dark ? 0.35 : 0.14), radius: 8, y: 3)
            .fixedSize()
    }

    private struct BubbleShape: Shape {
        let tail: CGFloat
        func path(in rect: CGRect) -> Path {
            let r: CGFloat = 12
            let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width - tail, height: rect.height)
            let mid = body.midY
            var p = Path()
            p.move(to: CGPoint(x: body.minX + r, y: body.minY))
            p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.maxY), radius: r)
            // The tail: eases out of the side and comes to a soft point, a little below the middle.
            p.addLine(to: CGPoint(x: body.maxX, y: mid - 7))
            p.addCurve(to: CGPoint(x: rect.maxX, y: mid + 3),
                       control1: CGPoint(x: body.maxX, y: mid - 1), control2: CGPoint(x: rect.maxX - 3, y: mid + 2))
            p.addCurve(to: CGPoint(x: body.maxX, y: mid + 8),
                       control1: CGPoint(x: rect.maxX - 3, y: mid + 5), control2: CGPoint(x: body.maxX + 1, y: mid + 7))
            p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY), radius: r)
            p.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.minY), radius: r)
            p.addArc(tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY), radius: r)
            p.closeSubpath()
            return p
        }
    }
}
