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
