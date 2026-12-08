import AppKit

// The crab's personality outside the cursor: what the notices say and the weekly word count.

// MARK: - Notices

/// Short, warm lines for the notice. Picked at random so it doesn't feel canned.
@MainActor
enum Quips {
    static func copied(_ result: StructuredText) -> String {
        if case .list(let list)? = result.blocks.first(where: { if case .list = $0 { true } else { false } }),
           list.items.count > 1, Bool.random() {
            return "Pinched a list of \(list.items.count)"
        }
        let words = CrabStats.wordCount(result)
        if words > 1, Bool.random() {
            return ["Nabbed \(words) words", "Snipped \(words) words"].randomElement()!
        }
        return ["Snipped!", "Pinched it!", "Got it!", "Nabbed!"].randomElement()!
    }

    /// The easter egg: the snipped text mentions crabs, so the crab in the notice dances.
    static let crabSpotted = "You snipped a crab! 🦀"
    static let noText = "Nothing to pinch here"
    static let noPermission = "I can’t see! Turn on Screen Recording for SnipSnip"
    static let failed = "Couldn’t read the screen. Try again?"
}

// MARK: - Weekly stats

/// How many words SnipSnip has pinched this week. Just a number, kept on this Mac.
@MainActor
final class CrabStats: ObservableObject {
    static let shared = CrabStats()
    @Published private(set) var wordsThisWeek = 0

    private let wordsKey = "statsWords", weekKey = "statsWeek"

    private init() { refresh() }

    nonisolated static func wordCount(_ result: StructuredText) -> Int {
        result.plainText(keepLineBreaks: false).split(whereSeparator: \.isWhitespace).count
    }

    private static var thisWeek: String {
        let parts = Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: .now)
        return "\(parts.yearForWeekOfYear ?? 0)-\(parts.weekOfYear ?? 0)"
    }

    /// Starts again from zero when a new week begins.
    func refresh() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: weekKey) != Self.thisWeek {
            defaults.set(Self.thisWeek, forKey: weekKey)
            defaults.set(0, forKey: wordsKey)
        }
        wordsThisWeek = defaults.integer(forKey: wordsKey)
    }

    func add(_ result: StructuredText) {
        refresh()
        wordsThisWeek += Self.wordCount(result)
        UserDefaults.standard.set(wordsThisWeek, forKey: wordsKey)
    }

    var line: String? {
        guard wordsThisWeek > 0 else { return nil }
        let number = wordsThisWeek.formatted()
        return "Pinched \(number) \(wordsThisWeek == 1 ? "word" : "words") this week 🦀"
    }
}
