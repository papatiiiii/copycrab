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

private struct ToastView: View {
    let message: String
    let symbol: String
    let animate: Bool
    @State private var shown = false

    /// "Copied" gets blue glass; other messages ("No text found") stay neutral.
    private var isSuccess: Bool { symbol == "checkmark.circle.fill" || symbol == "list.bullet" }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(isSuccess ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .frame(maxWidth: 340)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .padding(.vertical, 9)
        .modifier(Glass(blue: isSuccess))
        .scaleEffect(shown || !animate ? 1 : 0.94)
        .padding(20)   // room for the shadow
        .onAppear {
            withAnimation(.spring(duration: 0.28, bounce: 0.25)) { shown = true }
        }
    }
}

/// Glass behind the pill: Liquid Glass on macOS 26, a frosted pill before that. Blue for "Copied".
private struct Glass: ViewModifier {
    let blue: Bool
    private var tint: Color { Color(nsColor: .systemBlue).opacity(0.85) }

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(blue ? .regular.tint(tint) : .regular, in: Capsule(style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .background(blue ? Color(nsColor: .systemBlue).opacity(0.6) : .clear, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}
