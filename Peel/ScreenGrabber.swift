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
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])

        // Only the selected rectangle is captured, at the screen's full sharpness.
        let config = SCStreamConfiguration()
        config.sourceRect = region.rect
        config.width = Int(region.rect.width * region.scale)
        config.height = Int(region.rect.height * region.scale)
        config.showsCursor = false
        config.captureResolution = .best

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
