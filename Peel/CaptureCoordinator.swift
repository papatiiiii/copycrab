import AppKit

/// Runs one capture: dim the screens, let the user drag a box,
/// read the text inside it and put it on the clipboard.
@MainActor
final class CaptureCoordinator {
    static let shared = CaptureCoordinator()

    private var overlays: [SelectionWindow] = []

    func start() {
        guard overlays.isEmpty else { return }

        // macOS asks once for Screen Recording permission.
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            Toast.show(
                "Allow Peel in System Settings › Privacy & Security › Screen Recording",
                symbol: "lock.fill"
            )
            return
        }

        NSApp.activate()
        for screen in NSScreen.screens {
            let window = SelectionWindow(
                screen: screen,
                onSelect: { [weak self] rect in self?.finish(rect: rect, on: screen) },
                onCancel: { [weak self] in self?.dismissOverlays() }
            )
            window.orderFrontRegardless()
            overlays.append(window)
        }
        // The window under the mouse gets the keyboard, so Esc cancels.
        let mouse = NSEvent.mouseLocation
        (overlays.first { $0.frame.contains(mouse) } ?? overlays.first)?.makeKey()
    }

    private func dismissOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
    }

    private func finish(rect: CGRect, on screen: NSScreen) {
        dismissOverlays()

        let region = ScreenRegion(
            displayID: screen.displayID,
            // AppKit measures from the bottom-left, the screen grabber from the top-left.
            rect: CGRect(
                x: rect.minX,
                y: screen.frame.height - rect.maxY,
                width: rect.width,
                height: rect.height
            ),
            scale: screen.backingScaleFactor
        )

        Task {
            do {
                let image = try await ScreenGrabber.capture(region)
                let text = try await TextRecognizer.recognize(image, keepLineBreaks: Prefs.keepLineBreaks)

                guard !text.isEmpty else {
                    Toast.show("No text found", symbol: "text.magnifyingglass")
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                Toast.show("Copied", symbol: "checkmark.circle.fill")
                if Prefs.playSound { NSSound(named: "Pop")?.play() }
            } catch {
                Toast.show("Couldn’t read the screen", symbol: "exclamationmark.triangle.fill")
            }
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }
}
