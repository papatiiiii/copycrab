import AppKit

/// The last few things Copycrab captured, newest first, so they can be copied again
/// from the menu. Only Copycrab's own captures: nothing else on the clipboard is watched.
/// Kept on this Mac in ~/Library/Application Support/Copycrab/history.json.
@MainActor
final class CaptureHistory: ObservableObject {
    static let shared = CaptureHistory()
    static let limit = 15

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
        var link: URL? { LinkSnip.firstLink(in: result.plainText(lineBreaks: .keep)) }

        /// The whole snip for the preview beside the menu (up to ~400 characters). Lines that only wrapped
        /// are joined so sentences flow; paragraphs and list items keep their own lines.
        var preview: String {
            let text = result.plainText(lineBreaks: .smart)
            return text.count > 400 ? String(text.prefix(400)) + "…" : text
        }

        /// A short line for the menu: the first words, without bullets or numbers,
        /// cut at a word so the menu stays narrow.
        var title: String {
            let words: String
            switch result.blocks.first {
            case .list(let list): words = list.items.map(\.text).joined(separator: ", ")
            case .table(let table): words = (table.rows.first ?? []).filter { !$0.isEmpty }.joined(separator: ", ")
            case .paragraph(let lines): words = lines.joined(separator: " ")
            case nil: words = ""
            }
            let flat = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // As many words as fit in about the width of the stats line ("Pinched 1,342 words this week"),
            // so the titles never make the menu wider. Resting on a row shows the whole snip.
            let font = NSFont.menuFont(ofSize: 0)
            func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
            let maxWidth: CGFloat = 170
            guard width(flat) > maxWidth else { return flat }
            var title = ""
            for word in flat.split(separator: " ") {
                let longer = title.isEmpty ? String(word) : title + " " + word
                if width(longer + "…") > maxWidth { break }
                title = longer
            }
            if title.isEmpty { title = String(flat.prefix(16)) }
            return title.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
        }
    }

    @Published private(set) var entries: [Entry] = []

    /// The words of a snip with line breaks and spacing ignored, for spotting the same text snipped again.
    private static func sameTextKey(_ result: StructuredText) -> String {
        result.plainText(lineBreaks: .join).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private let file: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Copycrab", isDirectory: true)
        // The app used to be called SnipSnip: bring its history along the first time.
        let old = support.appendingPathComponent("SnipSnip", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path), FileManager.default.fileExists(atPath: old.path) {
            try? FileManager.default.moveItem(at: old, to: folder)
        }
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
        // The same text again moves to the top instead of appearing twice, even if the snip
        // came out with different line breaks or spacing this time.
        let key = Self.sameTextKey(result)
        entries.removeAll { $0.result == result || Self.sameTextKey($0.result) == key }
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
