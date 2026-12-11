import Foundation

/// Spots web addresses in a snip. OCR often breaks a long address with a space or a line break
/// ("https://exam ple.com/some-" / "page"), so a snip that is only an address gets stitched back together.
enum LinkSnip {
    struct Link {
        /// The address as it should be copied, spaces and line breaks taken out.
        let text: String
        /// The same address ready to open (with https:// added if the snip had none).
        let url: URL
        /// The site, for the notice's second line: "github.com".
        var domain: String {
            let host = url.host ?? text
            return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    /// The snip is a single web address (perhaps broken up by OCR): the cleaned-up address. Otherwise nil.
    static func link(in result: StructuredText) -> Link? {
        link(in: result.plainText(lineBreaks: .keep))
    }

    static func link(in text: String) -> Link? {
        var pieces = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !pieces.isEmpty, pieces.count <= 6 else { return nil }
        while let head = pieces[0].first, "(<[\"'“‘".contains(head) { pieces[0].removeFirst() }
        let lower = pieces[0].lowercased()
        let marked = lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.")
        // Several pieces are only stitched together when the first one clearly starts an address
        // and every break looks like it fell inside the address, so "see example.com" and
        // "https://a.com is great" stay sentences.
        if pieces.count > 1 {
            guard marked else { return nil }
            let glue = "/-._=?&#%~+:"
            for (before, after) in zip(pieces, pieces.dropFirst()) {
                let insideAddress = before.last.map { glue.contains($0) } == true
                    || after.first.map { glue.contains($0) } == true
                    || after.contains(where: { "/.=?&#".contains($0) })
                guard insideAddress else { return nil }
            }
        }

        var joined = pieces.joined()
        while let last = joined.last, ".,;:!?\"'’”)>]".contains(last), !(last == ")" && joined.contains("(")) {
            joined.removeLast()
        }
        guard !joined.isEmpty, let url = detectedLink(filling: joined) else { return nil }

        // Without https:// or www., only trust it if it has a path or a common ending: "notes.md" isn't a site.
        if !marked {
            let afterHost = joined.drop { $0 != "/" }
            let ending = (url.host ?? "").split(separator: ".").last.map { String($0).lowercased() } ?? ""
            guard afterHost.count > 1 || commonEndings.contains(ending) else { return nil }
        }
        // Opening an address typed without a scheme goes to https, not http.
        let secure = joined.contains("://") ? url : URL(string: "https://" + joined) ?? url
        return Link(text: joined, url: secure)
    }

    /// The first web address anywhere in the text.
    static func firstLink(in text: String) -> URL? {
        guard let detector else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap(\.url).first { isWeb($0) }
    }

    private static let commonEndings: Set<String> = ["com", "org", "net", "io", "dev", "app", "co", "ai", "edu", "gov",
                                                     "me", "uk", "eu", "be", "nl", "de", "fr", "ly", "gg", "so", "xyz"]

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") }

    /// A web link that covers the whole string, not just part of it.
    private static func detectedLink(filling text: String) -> URL? {
        let whole = NSRange(text.startIndex..., in: text)
        guard let match = detector?.firstMatch(in: text, range: whole), match.range == whole,
              let url = match.url, isWeb(url) else { return nil }
        return url
    }
}
