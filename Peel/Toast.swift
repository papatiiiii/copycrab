import SwiftUI

/// A small floating HUD near the bottom of the screen, like "Copied".
@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String, symbol: String) {
        panel?.orderOut(nil)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let host = NSHostingView(rootView: ToastView(message: message, symbol: symbol, animate: !reduceMotion))
        let size = host.fittingSize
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
        newPanel.ignoresMouseEvents = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.contentView = host

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            newPanel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 72))
        }

        newPanel.alphaValue = 0
        newPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : 0.18
            newPanel.animator().alphaValue = 1
        }
        panel = newPanel

        let visibleFor: Duration = message.count > 24 ? .seconds(4) : .seconds(1.2)
        Task { @MainActor in
            try? await Task.sleep(for: visibleFor)
            guard panel === newPanel else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0.1 : 0.3
                newPanel.animator().alphaValue = 0
            } completionHandler: {
                newPanel.orderOut(nil)
            }
        }
    }
}

struct ToastView: View {
    let message: String
    let symbol: String
    let animate: Bool
    @State private var shown = false

    /// "Copied" gets blue glass; other messages ("No text found") stay neutral.
    private var isSuccess: Bool { symbol == "checkmark.circle.fill" || symbol == "list.bullet" }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
            Text(message)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(isSuccess ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .frame(maxWidth: 340)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 7)
        .modifier(Glass(blue: isSuccess))
        .scaleEffect(shown || !animate ? 1 : 0.94)
        .padding(20)   // room for the shadow
        .onAppear {
            withAnimation(.spring(duration: 0.28, bounce: 0.25)) { shown = true }
        }
    }
}

/// Glass behind the pill. "Copied" is blue glass: a see-through blue body, a bright sheen
/// across the top and a fine light rim. Drawn by hand so it looks the same in any window.
struct Glass: ViewModifier {
    let blue: Bool

    func body(content: Content) -> some View {
        let shape = Capsule(style: .continuous)
        if blue {
            content
                .background {
                    ZStack {
                        // Real blur of what's behind, always in its "active" look.
                        ActiveBlur().clipShape(shape)
                        // See-through blue, nearly flat.
                        shape.fill(LinearGradient(
                            colors: [Color(red: 0.16, green: 0.56, blue: 1.0).opacity(0.72),
                                     Color(red: 0.04, green: 0.46, blue: 1.0).opacity(0.80)],
                            startPoint: .top, endPoint: .bottom))
                        // A soft wash of light, strongest at the very top.
                        shape.fill(LinearGradient(
                            stops: [.init(color: .white.opacity(0.22), location: 0),
                                    .init(color: .clear, location: 0.6)],
                            startPoint: .top, endPoint: .bottom))
                    }
                }
                // Glass edge: light catches the top-left and bottom-right of the rim.
                .overlay(shape.strokeBorder(LinearGradient(
                    stops: [.init(color: .white.opacity(0.55), location: 0),
                            .init(color: .white.opacity(0.12), location: 0.45),
                            .init(color: .white.opacity(0.12), location: 0.6),
                            .init(color: .white.opacity(0.3), location: 1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

/// A blur of whatever is behind the window, kept in its active (colourful) state
/// even though the toast window never becomes the active one.
private struct ActiveBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
