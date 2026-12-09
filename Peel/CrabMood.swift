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
    static let crabSpotted = "psst… you snipped a crab 🦀"
    static let noText = "Nothing to pinch here"

    /// For the first few snips, a hint about ⇧. Once ⇧ has been used, never again.
    static func shiftTip(usedShift: Bool) -> String? {
        let key = "shiftTipCount", defaults = UserDefaults.standard
        let count = defaults.integer(forKey: key)
        if usedShift { defaults.set(99, forKey: key); return nil }
        guard count < 5 else { return nil }
        defaults.set(count + 1, forKey: key)
        return "Tip: hold ⇧ while dragging for a one-liner"
    }
    static let noPermission = "I can’t see! Turn on Screen Recording for SnipSnip"
    static let failed = "Couldn’t read the screen. Try again?"
}

// MARK: - Daily hello

/// Once a day the crab says hello: a wave the first time it appears, and a greeting on the
/// notice's small second line for the first snip (unless that line has something more useful).
@MainActor
enum Greeting {
    private static var today: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// True once per day: the first time the crab appears. Marks it as used.
    static func takeDailyWave() -> Bool { take("helloWaveDay") }

    /// The greeting for today's first snip, or nil if it has been shown already. Marks it as shown.
    static func takeDailyLine() -> String? { take("helloLineDay") ? line : nil }

    private static func take(_ key: String) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: key) != today else { return false }
        defaults.set(today, forKey: key)
        return true
    }

    private static var line: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 4..<12: return "Morning! ☀️"
        case 12..<17: return "Afternoon! 🌤"
        case 17..<22: return "Evening! 🌙"
        default: return "Late one, huh? 🌙"
        }
    }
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
        result.plainText(lineBreaks: .join).split(whereSeparator: \.isWhitespace).count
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
        // Short, so it doesn't widen the menu.
        return "\(number) \(wordsThisWeek == 1 ? "word" : "words") this week 🦀"
    }
}
