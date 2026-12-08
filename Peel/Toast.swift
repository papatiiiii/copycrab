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

struct ToastView: View {
    let message: String
    let symbol: String
    let animate: Bool
    @State private var landed = false
    @State private var bounce = false

    /// "Copied" gets a blue symbol; other messages ("No text found") stay monochrome.
    private var isSuccess: Bool { symbol == "checkmark.circle.fill" || symbol == "list.bullet" }

    var body: some View {
        // A rounded rectangle with Apple's continuous (squircle) corners, not a full capsule.
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                // A white tick on a solid blue disc; other symbols in plain grey.
                .symbolRenderingMode(symbol == "checkmark.circle.fill" ? .palette : .monochrome)
                .foregroundStyle(symbol == "checkmark.circle.fill" ? AnyShapeStyle(.white) : AnyShapeStyle(isSuccess ? Color(nsColor: .systemBlue) : .secondary),
                                 Color(nsColor: .systemBlue))
                .symbolEffect(.bounce, value: bounce)
            Text(message)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 340)
        .padding(.leading, 14)
        .padding(.trailing, 20)
        .padding(.vertical, 12)
        // The same frosted material as macOS menus and popovers, following light and dark mode.
        .background(ActiveMaterial().clipShape(shape))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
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
                // The checkmark gives a little bounce just after the pill lands.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    bounce.toggle()
                }
            } else {
                landed = true
            }
        }
    }
}

/// The system's frosted material, kept in its active look although the toast window never is.
private struct ActiveMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
