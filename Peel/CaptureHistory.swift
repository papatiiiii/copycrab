import Foundation

/// The last few things SnipSnip captured, newest first, so they can be copied again
/// from the menu. Only SnipSnip's own captures: nothing else on the clipboard is watched.
/// Kept on this Mac in ~/Library/Application Support/SnipSnip/history.json.
@MainActor
final class CaptureHistory: ObservableObject {
    static let shared = CaptureHistory()
    static let limit = 10

    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        var result: StructuredText
        var date: Date

        /// One line for the menu: the start of the text, with an ellipsis when it's cut.
        var title: String {
            let flat = result.plainText(keepLineBreaks: false)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            return flat.count > 40 ? flat.prefix(40).trimmingCharacters(in: .whitespaces) + "…" : flat
        }
        var symbol: String { result.hasLists ? "list.bullet" : "text.alignleft" }
    }

    @Published private(set) var entries: [Entry] = []

    private let file: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SnipSnip", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("history.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    func add(_ result: StructuredText) {
        guard Prefs.keepHistory, !result.isEmpty else { return }
        // The same text again moves to the top instead of appearing twice.
        entries.removeAll { $0.result == result }
        entries.insert(Entry(result: result, date: .now), at: 0)
        entries = Array(entries.prefix(Self.limit))
        save()
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: file)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// "now", "5 min", "2 hr", "Mon": short enough to sit beside the text.
    static func shortTime(_ date: Date) -> String {
        let seconds = Date.now.timeIntervalSince(date)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) hr" }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}
