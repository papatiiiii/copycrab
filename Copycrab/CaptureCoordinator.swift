import AppKit

/// Runs one capture: dim the screens, let the user drag a box,
/// read the text inside it and put it on the clipboard.
@MainActor
final class CaptureCoordinator {
    static let shared = CaptureCoordinator()

    private var overlays: [SelectionWindow] = []
    private var resignObserver: NSObjectProtocol?
    private var becomeActiveObserver: NSObjectProtocol?
    /// The app you were in when the capture started; it gets focus back afterwards.
    private var previousApp: NSRunningApplication?

    func start() {
        guard overlays.isEmpty else { return }
        Welcome.noticeShortcut()

        // macOS asks once for Screen Recording permission. After that, only the notice's button gets you there.
        guard ScreenAccess.granted else {
            if !ScreenAccess.pretendOff { CGRequestScreenCaptureAccess() }
            Toast.show(Quips.noPermission, crab: .dozing,
                       action: Toast.Action(title: "Open Settings") { ScreenAccess.openSettings(); return "Opening Settings…" })
            return
        }

        previousApp = NSWorkspace.shared.frontmostApplication
        // Copycrab has to be the active app for its pointer to show. The polite activate() can be turned down
        // (it was when started from the menu, so the normal pointer stayed until a click), so insist.
        NSApp.activate(ignoringOtherApps: true)
        // Before Crabby's first-ever entrance the normal pointer stays until the big crab takes its place,
        // so the small crab doesn't show first.
        let firstMeeting = Greeting.firstMeetingPending && !CrabCursor.reduceMotion
        (firstMeeting ? NSCursor.arrow : CrabCursor.cursor(CrabCursor.Pose(basket: Basket.shared.isCollecting, basketFill: Basket.shared.fill))).push()
        ScreenGrabber.prepare()
        CrabSounds.wake()
        for screen in NSScreen.screens {
            let window = SelectionWindow(
                screen: screen,
                onSelect: { [weak self] rect, oneLine, secret in self?.finish(rect: rect, on: screen, oneLine: oneLine, secret: secret) },
                onCancel: { [weak self] in self?.dismissOverlays() }
            )
            window.orderFrontRegardless()
            overlays.append(window)
        }
        // Switching to another app (⌘Tab, a click in the Dock) cancels the capture.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismissOverlays() }
        }
        // If becoming active lands a moment later, show the crab then rather than waiting for the mouse to move.
        becomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.overlays.forEach { $0.showCursor() } }
        }
        // The window under the mouse gets the keyboard, so Esc cancels.
        let mouse = NSEvent.mouseLocation
        (overlays.first { $0.frame.contains(mouse) } ?? overlays.first)?.makeKey()
    }

    private func dismissOverlays() {
        guard !overlays.isEmpty else { return }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let becomeActiveObserver { NotificationCenter.default.removeObserver(becomeActiveObserver) }
        becomeActiveObserver = nil
        overlays.forEach { $0.tearDown(); $0.orderOut(nil) }
        overlays.removeAll()
        CrabSounds.rest()
        // Put the normal pointer back straight away, and hand focus back to the app you were in,
        // so the crab doesn't linger until the next click.
        NSCursor.pop()
        NSCursor.arrow.set()
        if let previousApp, previousApp != NSRunningApplication.current {
            previousApp.activate()
        } else if Welcome.windowNumber == nil {
            NSApp.deactivate()
        }
        previousApp = nil
    }

    /// For --snip-test: runs everything after let go on a fixed part of the screen.
    func finishForTest() {
        let screen = NSScreen.main!
        finish(rect: CGRect(x: 200, y: screen.frame.height - 500, width: 700, height: 300), on: screen, oneLine: false, secret: false)
    }

    /// `secret`: ⌥ was held. Nothing goes into history or stats, and the clipboard is marked concealed
    /// so clipboard managers don't keep it either.
    private func finish(rect: CGRect, on screen: NSScreen, oneLine: Bool, secret: Bool) {
        let letGo = Date.now
        dismissOverlays()
        // The notice appears the moment you let go and fills in when the text is read.
        Clipboard.concealed = secret
        let basket = Basket.shared
        let collecting = basket.isCollecting
        let outfit = Toast.Outfit(ninja: secret, pennant: oneLine, basket: collecting, basketFill: basket.fill)
        Toast.showPending(collecting ? "Adding to the basket…" : secret ? "Pinching in secret…" : oneLine ? "Pinching a one-liner…" : "Pinching…", outfit: outfit)
        // The snip sounds as you let go, with the claw closing: the notice filling in is the "got it".
        CrabSounds.snip()
        Timing.note("overlay gone, notice up", since: letGo)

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
            Timing.note("capture task started (since let go)", since: letGo)
            do {
                var step = Date.now
                let image = try await ScreenGrabber.capture(region)
                Timing.note("screen capture", since: step)
                step = Date.now
                // Look for a QR code while the text is being read.
                async let qr = QRReader.payload(in: image)
                let result = try await TextRecognizer.recognize(image, keepStructure: Prefs.keepStructure)
                Timing.note("text recognition", since: step)
                defer { Timing.note("let go → result in notice", since: letGo) }
                let testing = CommandLine.arguments.contains("--snip-test")   // leaves history and clipboard alone
                let keep = !testing && !secret   // history and stats
                // Collect mode: the pinch goes in the basket and the clipboard gets the whole basket.
                // (Checked again now: Done may have been pressed while this pinch was being read.)
                @MainActor func collected(_ text: String) -> Bool {
                    guard collecting, basket.isCollecting, !testing else { return false }
                    basket.add(text)
                    basket.showAdded(outfit: outfit)
                    return true
                }
                // A QR code in the box: what's inside it is what you're after, not the text around it.
                if let payload = await qr {
                    Welcome.noticePinch(payload, oneLine: oneLine, secret: secret)
                    if keep {
                        CaptureHistory.shared.add(StructuredText(blocks: [.paragraph(lines: [payload])]))
                    }
                    if collected(LinkSnip.link(in: payload)?.text ?? payload) { return }
                    if let link = LinkSnip.link(in: payload) {
                        if !testing { Clipboard.write(link.text) }
                        Toast.show(Quips.verb() + " a QR code", crab: .caught, tip: secret ? Quips.secretTip : link.domain, action: Self.open(link.url, title: "Open"), outfit: outfit)
                    } else {
                        if !testing { Clipboard.write(payload) }
                        let preview = payload.count > 32 ? String(payload.prefix(31)) + "…" : payload
                        // A QR code holding an email address, phone number, address, date or colour gets its button.
                        let smart = SmartCatch.whole(payload)
                        Toast.show(Quips.verb() + " a QR code", crab: .caught, tip: secret ? Quips.secretTip : smart?.tip ?? preview,
                                   action: smart?.action ?? LinkSnip.firstLink(in: payload).map { Self.open($0, title: "Open link") },
                                   swatch: smart?.swatch, outfit: outfit)
                    }
                    return
                }
                Welcome.noticePinch(result.isEmpty ? nil : result.plainText(lineBreaks: .keep), oneLine: oneLine, secret: secret)
                guard !result.isEmpty else {
                    Toast.show(Quips.noText, crab: .sad, outfit: outfit)
                    CrabSounds.nothing()
                    return
                }
                let mode: LineBreaks = oneLine ? .join : Prefs.lineBreaks
                step = Date.now
                if keep {
                    CaptureHistory.shared.add(result)
                    CrabStats.shared.add(result)
                }
                Timing.note("history + stats", since: step)
                if collected(Self.collectText(result, lineBreaks: mode, oneLine: oneLine)) { return }
                // Code: copied exactly, indentation and all, with "As text" in case it was really prose.
                if result.isCode == true, !oneLine {
                    if !testing { Clipboard.write(result, lineBreaks: .keep) }
                    let lines = result.plainText(lineBreaks: .keep).components(separatedBy: "\n").count
                    let size = lines == 1 ? "1 line" : "\(lines) lines"
                    let tip = CodeReader.language(result.plainText(lineBreaks: .keep).components(separatedBy: "\n")).map { "\(size) of \($0)" } ?? size
                    let prose = result.asProse ?? []
                    Toast.show(secret ? "Pinched a snippet in secret" : Quips.verb() + " a snippet", crab: .caught, tip: secret ? Quips.secretTip : tip,
                               action: prose.isEmpty ? nil : Toast.Action(title: "As text") {
                                   let text = prose.joined(separator: "\n")
                                   Clipboard.write(Prefs.tidyUp ? TextTidy.tidy(text) : text)
                                   return "Copied as text ✓"
                               }, outfit: outfit)
                    return
                }
                // A table: copied so spreadsheets put each value in its own cell, with "As text" for plain lines.
                if result.hasTables, !oneLine {
                    if !testing { Clipboard.write(result, lineBreaks: mode) }
                    Toast.show(secret ? "Pinched a table in secret" : Quips.verb() + " a table", crab: .caught,
                               tip: secret ? Quips.secretTip : Self.tableSize(result), action: Self.asText(result), outfit: outfit)
                    return
                }
                // A snip that is just a web address: copy it stitched back together and offer to open it.
                if let link = LinkSnip.link(in: result) {
                    if !testing { Clipboard.write(link.text) }
                    Toast.show(secret ? "Pinched a link in secret" : Quips.verb() + " a link", crab: .caught,
                               tip: secret ? Quips.secretTip : link.domain, action: Self.open(link.url, title: "Open"), outfit: outfit)
                    return
                }
                step = Date.now
                if !testing {
                    // A place: copied as usual, less a pin the reader turned into a stray character.
                    let copied = result.plainText(lineBreaks: mode), place = SmartCatch.placeCopy(copied)
                    if place != copied { Clipboard.write(place) } else { Clipboard.write(result, lineBreaks: mode) }
                }
                Timing.note("clipboard write", since: step)
                // Smart catches: a snip that is a date, address, email address, phone number or colour.
                let text = result.plainText(lineBreaks: .keep)
                if let smart = SmartCatch.whole(text) {
                    Toast.show(secret ? smart.message + " in secret" : smart.message, crab: .caught,
                               tip: secret ? Quips.secretTip : smart.tip, action: smart.action, swatch: smart.swatch, outfit: outfit)
                    return
                }
                // Easter egg: snip the word "crab" and the crab in the notice dances. The notice still says
                // what was copied; the reason for the dance is just the small second line.
                let aboutCrabs = result.plainText(lineBreaks: .join).range(of: "crab", options: .caseInsensitive) != nil
                let message = secret ? "Pinched in secret" : oneLine ? "Pinched as a one-liner" : Quips.copied(result)
                Toast.show(message, crab: aboutCrabs ? .dance : .caught,
                           tip: secret ? Quips.secretTip : aboutCrabs ? Quips.crabSpotted
                                : SmartCatch.total(of: text) ?? Quips.shiftTip(usedShift: oneLine),
                           action: Self.noticeAction(for: result, copiedAs: mode), outfit: outfit)
            } catch {
                Toast.show(Quips.failed, symbol: "exclamationmark.triangle")
            }
        }
    }
}

extension CaptureCoordinator {

    /// What a pinch adds to the basket: the same text a normal pinch would copy, as plain text.
    static func collectText(_ result: StructuredText, lineBreaks mode: LineBreaks, oneLine: Bool) -> String {
        if result.isCode == true, !oneLine { return result.plainText(lineBreaks: .keep) }
        if let link = LinkSnip.link(in: result) { return link.text }
        return SmartCatch.placeCopy(result.plainText(lineBreaks: mode))
    }

    /// The notice's button: switch the line breaks if that matters, otherwise open a link the snip contains.
    static func noticeAction(for result: StructuredText, copiedAs mode: LineBreaks) -> Toast.Action? {
        if let other = otherVersion(of: result, copiedAs: mode) { return other }
        let text = result.plainText(lineBreaks: .keep)
        return LinkSnip.firstLink(in: text).map { open($0, title: "Open link") } ?? SmartCatch.firstAction(in: text)
    }

    /// "4 × 6" (columns × rows), or "2 tables".
    static func tableSize(_ result: StructuredText) -> String {
        let tables = result.tables
        guard tables.count == 1, let table = tables.first else { return "\(tables.count) tables" }
        return "\(table.columnCount) × \(table.rows.count)"
    }

    static func asText(_ result: StructuredText) -> Toast.Action {
        Toast.Action(title: "As text") { Clipboard.write(result.textWithoutTables); return "Copied as text ✓" }
    }

    static func open(_ url: URL, title: String) -> Toast.Action {
        Toast.Action(title: title) { NSWorkspace.shared.open(url); return "Opened ✓" }
    }

    /// The notice's quick fix: "One line" if what was copied has line breaks, "Keep lines" if they were joined.
    static func otherVersion(of result: StructuredText, copiedAs mode: LineBreaks) -> Toast.Action? {
        if result.hasLineBreaks(mode) {
            return Toast.Action(title: "One line") { Clipboard.write(result, lineBreaks: .join); return "One line ✓" }
        }
        if result.hasLineBreaks(.keep) {
            return Toast.Action(title: "Keep lines") { Clipboard.write(result, lineBreaks: .keep); return "Lines kept ✓" }
        }
        return nil
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }
}

/// Whether Copycrab may read the screen (Screen Recording), checked every couple of seconds
/// so the menu and Settings can say so, and clear the warning by themselves once it's on.
@MainActor
final class ScreenAccess: ObservableObject {
    static let shared = ScreenAccess()
    /// For checking the look: --no-permission makes the whole app behave as if Screen Recording were off.
    static let pretendOff = CommandLine.arguments.contains("--no-permission") || CommandLine.arguments.contains("--welcome-no-permission")
    static var granted: Bool { !pretendOff && CGPreflightScreenCaptureAccess() }
    /// The first ask this launch may put up macOS's notice. Later asks open the page itself (see openSettings).
    private static var didAsk = false

    @Published private(set) var isGranted = ScreenAccess.granted
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = ScreenAccess.granted
                if self?.isGranted != now { self?.isGranted = now }
            }
        }
    }

    /// System Settings, at the Screen Recording page. The first time, asking puts up macOS's own notice
    /// (which also puts Copycrab in the list), with its own button to that same page. Opening the page as well
    /// covered the notice before it could be read and left it hanging about. So the page only opens by itself
    /// when no new notice turns up (macOS shows it once per app; one left over from before doesn't count).
    /// Asked again — the notice was dismissed, or the person came back with the permission still off — the
    /// page opens straight away. Waiting that second and checking again can still see the notice and then
    /// never open the page.
    static func openSettings() {
        guard !pretendOff else { return openSettingsPage() }
        if didAsk {
            // Ask again so Copycrab is in the list, then open the page itself. No one-second wait:
            // that check can still see the notice (the person dismissed it, or it hasn't gone yet) and skip the page.
            CGRequestScreenCaptureAccess()
            openSettingsPage()
            return
        }
        let before = systemNotices
        CGRequestScreenCaptureAccess()
        didAsk = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if systemNotices.isSubset(of: before) { openSettingsPage() }
        }
    }

    private static func openSettingsPage() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The windows of macOS's "would like to record this computer's screen" notices on screen. Window owners
    /// can be read without the permission (window titles can't).
    private static var systemNotices: Set<Int> {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(windows.filter { ($0[kCGWindowOwnerName as String] as? String) == "universalAccessAuthWarn" }
            .compactMap { $0[kCGWindowNumber as String] as? Int })
    }
}
