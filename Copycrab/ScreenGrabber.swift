import ScreenCaptureKit

struct ScreenRegion {
    let displayID: CGDirectDisplayID
    /// In points, measured from the top-left of that display.
    let rect: CGRect
    let scale: CGFloat
}

/// Takes a picture of one region of the screen, leaving out Copycrab's own windows.
@MainActor
enum ScreenGrabber {
    enum GrabError: Error { case displayNotFound }

    /// Asking the system which displays and apps there are takes a moment, so it's done
    /// while you drag, not after you let go.
    private static var prepared: Task<SCShareableContent, Error>?

    static func prepare() {
        prepared = Task { try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
    }

    static func capture(_ region: ScreenRegion) async throws -> CGImage {
        let pending = prepared ?? Task { try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
        prepared = nil
        let content = try await pending.value
        guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
            throw GrabError.displayNotFound
        }
        let ownApp = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        // Except the welcome window, whose try-it card is there to be pinched.
        let welcome = content.windows.filter { Welcome.windowNumber == Int($0.windowID) }
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: welcome)

        // Only the selected rectangle is captured, at the screen's full sharpness.
        let config = SCStreamConfiguration()
        // Snapped outward to whole screen pixels. A box that starts half a pixel off (trackpads give fractional
        // positions) makes the capture resample every pixel, which blurs small text just enough for the reader
        // to see "Gente" for "Genie" and "avallable" for "available", especially on non-Retina screens.
        let s = region.scale
        let minX = (region.rect.minX * s).rounded(.down), minY = (region.rect.minY * s).rounded(.down)
        let maxX = (region.rect.maxX * s).rounded(.up), maxY = (region.rect.maxY * s).rounded(.up)
        config.sourceRect = CGRect(x: minX / s, y: minY / s, width: (maxX - minX) / s, height: (maxY - minY) / s)
        config.width = Int(maxX - minX)
        config.height = Int(maxY - minY)
        config.showsCursor = false
        config.captureResolution = .best

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
