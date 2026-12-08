import ScreenCaptureKit

struct ScreenRegion {
    let displayID: CGDirectDisplayID
    /// In points, measured from the top-left of that display.
    let rect: CGRect
    let scale: CGFloat
}

/// Takes a picture of one region of the screen, leaving out Peel's own windows.
enum ScreenGrabber {
    enum GrabError: Error { case displayNotFound }

    static func capture(_ region: ScreenRegion) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
            throw GrabError.displayNotFound
        }
        let ownApp = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.sourceRect = region.rect
        config.width = Int(region.rect.width * region.scale)
        config.height = Int(region.rect.height * region.scale)
        config.showsCursor = false
        config.captureResolution = .best

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
