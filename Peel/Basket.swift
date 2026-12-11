import AppKit

/// Collect mode: while it's on, each pinch is added to the basket instead of replacing what was copied,
/// and the clipboard always holds everything in the basket, in order, a blank line between pinches.
/// Switched on from the menu ("Collect Pinches"); the notice's Done button or the menu switches it off.
@MainActor
final class Basket: ObservableObject {
    static let shared = Basket()

    @Published private(set) var isCollecting = false
    @Published private(set) var pieces: [String] = []

    var count: Int { pieces.count }
    /// How full Crabby's basket looks: empty, one snip, or two.
    var fill: Int { min(count, 2) }
    /// The notice crab's outfit while collecting.
    var outfit: Toast.Outfit { Toast.Outfit(basket: true, basketFill: fill) }
    var text: String { pieces.joined(separator: "\n\n") }
    var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }

    /// "3 pinches · 41 words"
    var summary: String {
        let pinches = count == 1 ? "1 pinch" : "\(count) pinches"
        let words = wordCount == 1 ? "1 word" : "\(wordCount) words"
        return "\(pinches) · \(words)"
    }

    /// `notice`: say so in a notice. Not when a pinch starts straight away (the pinch itself shows the basket).
    func start(notice: Bool = true) {
        pieces = []
        isCollecting = true
        guard notice else { return }
        Toast.show("Collecting pinches", crab: .caught, tip: "Each pinch goes in the basket",
                   action: doneAction, outfit: Toast.Outfit(basket: true))
    }

    /// Stops collecting. What was collected stays on the clipboard.
    func stop() {
        isCollecting = false
        pieces = []
    }

    func toggle() { isCollecting ? stop() : start() }

    /// Adds a pinch and puts the whole basket on the clipboard.
    func add(_ piece: String) {
        let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pieces.append(trimmed)
        copyAll()
    }

    /// Takes the last pinch back out (the notice's Undo).
    func removeLast() {
        guard !pieces.isEmpty else { return }
        pieces.removeLast()
        copyAll()
    }

    func copyAll() {
        Clipboard.write(text)
    }

    /// The notice's button while collecting: stop, keeping what's on the clipboard.
    var doneAction: Toast.Action {
        Toast.Action(title: "Done") { [weak self] in
            guard let self else { return "Done ✓" }
            let n = self.count
            self.stop()
            return n == 0 ? "Stopped collecting" : n == 1 ? "1 pinch copied ✓" : "All \(n) pinches copied ✓"
        }
    }

    /// The notice after a pinch went in the basket.
    func showAdded(outfit: Toast.Outfit) {
        var outfit = outfit
        outfit.basketFill = fill
        Toast.show(count == 1 ? "First in the basket" : "Added to the basket", crab: .caught,
                   tip: outfit.ninja ? summary + " · " + Quips.secretTip : summary, action: doneAction, outfit: outfit)
    }
}
