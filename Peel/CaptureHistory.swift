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

        /// When it was snipped, short and quiet: "just now", "2 min ago", "1 hr ago", or the day.
        var whenSnipped: String {
            let seconds = Date.now.timeIntervalSince(date)
            if seconds < 60 { return "just now" }
            if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
            if Calendar.current.isDateInToday(date) { return "\(Int(seconds / 3600)) hr ago" }
            if Calendar.current.isDateInYesterday(date) { return "yesterday" }
            return date.formatted(.dateTime.weekday(.wide))
        }

        /// The first web link in the snip, if there is one.
        var link: URL? {
            let text = result.plainText(lineBreaks: .keep)
            guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
            return detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.url
                .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        }

        /// The whole snip for the tooltip (up to ~300 characters, line breaks kept).
        var preview: String {
            let text = result.plainText(lineBreaks: Prefs.lineBreaks)
            return text.count > 300 ? String(text.prefix(300)) + "…" : text
        }

        /// A short line for the menu: the first words, without bullets or numbers,
        /// cut at a word so the menu stays narrow.
        var title: String {
            let words: String
            switch result.blocks.first {
            case .list(let list): words = list.items.map(\.text).joined(separator: ", ")
            case .paragraph(let lines): words = lines.joined(separator: " ")
            case nil: words = ""
            }
            let flat = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let limit = 24
            guard flat.count > limit else { return flat }
            let cut = flat.prefix(limit)
            let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
            return atWord.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
        }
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
}
