import AppKit
import SwiftUI

/// Resting on a recent catch in the menu shows the whole snip in a small frosted panel beside the menu.
/// The menu itself stays the real system menu: this only watches which item is highlighted
/// (SwiftUI owns the menu, so there's no delegate to hook) and shows a separate window next to it.
@MainActor
final class CatchPreview {
    static let shared = CatchPreview()

    private var menu: NSMenu?
    private var timer: Timer?
    private var highlighted: NSMenuItem?
    private var highlightedSince = Date.distantFuture
    private var shownFor: NSMenuItem?
    private var panel: NSPanel?

    private let delay: TimeInterval = 0.4
    private let maxWidth: CGFloat = 280

    func start() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { note in
            let menu = note.object as? NSMenu
            MainActor.assumeIsolated { CatchPreview.shared.began(menu) }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CatchPreview.shared.ended() }
        }
    }

    private func began(_ menu: NSMenu?) {
        guard let menu, menu.supermenu == nil else { return }
        self.menu = menu
        highlighted = nil
        timer?.invalidate()
        // Runs while the menu is open too (the run loop is in event-tracking mode then).
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { CatchPreview.shared.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func ended() {
        timer?.invalidate(); timer = nil
        menu = nil; highlighted = nil
        hide()
    }

    private func tick() {
        guard let menu else { return }
        // Follow open submenus ("Older") down to the item actually highlighted.
        var current = menu.highlightedItem
        while let submenu = current?.submenu, let inner = submenu.highlightedItem { current = inner }
        if current !== highlighted {
            highlighted = current
            highlightedSince = .now
            hide()
        }
        guard let current, shownFor !== current, Date.now.timeIntervalSince(highlightedSince) >= delay,
              let entry = CaptureHistory.shared.entries.first(where: { $0.title == current.title }) else { return }
        show(entry, for: current)
    }

    private func hide() {
        shownFor = nil
        panel?.orderOut(nil)
    }

    private func show(_ entry: CaptureHistory.Entry, for item: NSMenuItem) {
        shownFor = item
        let table = entry.result.tables.first
        let width = table == nil ? maxWidth : 360   // a table gets a bit more room
        let host = NSHostingController(rootView: CatchPreviewView(text: entry.preview, table: table, when: entry.whenSnipped, maxWidth: width))
        let size = host.sizeThatFits(in: CGSize(width: width, height: 1000))
        let panel = self.panel ?? makePanel()
        self.panel = panel
        host.view.frame = NSRect(origin: .zero, size: size)
        panel.contentViewController = host
        panel.setContentSize(size)
        panel.setFrameOrigin(origin(for: size))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    /// For --show-preview: the card for a capture, in the middle of the main screen.
    func debugShow(_ result: StructuredText) {
        let entry = CaptureHistory.Entry(result: result, date: .now)
        let table = result.tables.first
        let width = table == nil ? maxWidth : 360
        let host = NSHostingController(rootView: CatchPreviewView(text: entry.preview, table: table, when: entry.whenSnipped, maxWidth: width))
        let size = host.sizeThatFits(in: CGSize(width: width, height: 1000))
        let panel = makePanel()
        self.panel = panel
        panel.contentViewController = host
        panel.setContentSize(size)
        let screen = NSScreen.main!.frame
        panel.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2))
        panel.orderFrontRegardless()
        print("preview at \(panel.frame)")
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }

    /// Beside the menu, level with the pointer's row; on the other side if there's no room.
    private func origin(for size: CGSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let menuFrame = Self.menuWindowFrame(near: mouse)
        let screen = NSScreen.screens.first { $0.frame.contains(menuFrame?.origin ?? mouse) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let gap: CGFloat = 6
        var x: CGFloat, y: CGFloat
        if let menuFrame {
            x = menuFrame.maxX + gap
            if x + size.width > area.maxX { x = menuFrame.minX - gap - size.width }
            let rowY = menuFrame.contains(mouse) ? mouse.y : menuFrame.maxY - 40
            y = rowY + 14 - size.height   // top of the panel just above the highlighted row
        } else {
            x = mouse.x + 16; y = mouse.y - size.height / 2
        }
        x = min(max(x, area.minX + 4), area.maxX - size.width - 4)
        y = min(max(y, area.minY + 4), area.maxY - size.height - 4)
        return NSPoint(x: x, y: y)
    }

    /// The open menu's window, from the window server (it isn't one of our NSWindows).
    private static func menuWindowFrame(near mouse: NSPoint) -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let frames: [NSRect] = list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int) == pid,
                  (info[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 40 else { return nil }
            // Window server measures from the top-left of the main screen; AppKit from the bottom-left.
            return NSRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
        }
        return frames.first { $0.contains(mouse) } ?? frames.first
    }
}

struct CatchPreviewView: View {
    let text: String
    var table: StructuredText.Table?
    let when: String
    let maxWidth: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            if let table {
                TablePreview(table: table)
            } else {
                Text(text)
                    .font(.system(size: 12.5))
                    .lineLimit(8)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(when)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        // No flexible frame here: it would stretch every card to the full width. The width offered when
        // measuring caps it, so short snips get a snug card.
        .background(ActiveMaterial(material: .menu).clipShape(shape))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .clipShape(shape)
    }
}

/// A snipped table in the preview card: the first rows and columns as a small grid, the top row bold.
private struct TablePreview: View {
    let table: StructuredText.Table
    private let maxRows = 8, maxColumns = 5

    var body: some View {
        let columns = min(table.columnCount, maxColumns)
        let rows = Array(table.rows.prefix(maxRows))
        VStack(alignment: .leading, spacing: 4) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { c in
                            Text(c < rows[r].count ? rows[r][c] : "")
                                .font(.system(size: 12, weight: r == 0 ? .semibold : .regular))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
            }
            if table.rows.count > maxRows || table.columnCount > maxColumns {
                Text("\(table.columnCount) × \(table.rows.count) in all")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
