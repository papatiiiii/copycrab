import AppKit

/// Smart catches: a pinch that is a date, an address, a place ("Duinbergen, Belgium"), an email address, a phone number or a colour gets a
/// notice that knows what it is, with a button to use it. A column of numbers gets its total.
/// What's copied never changes: this only decides what the notice says and offers.
enum SmartCatch {
    struct Catch {
        var message: String
        var tip: String?
        var action: Toast.Action?
        var swatch: NSColor?
    }

    /// The snip *is* one of these things (not a sentence that happens to contain one).
    static func whole(_ text: String) -> Catch? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 160 else { return nil }
        if let colour = colour(in: text) { return colour }
        if let place = place(in: text) {
            return Catch(message: Quips.verb() + " a place", tip: place, action: maps(place))
        }
        let flat = text.replacingOccurrences(of: "\n", with: ", ")
        // "Prešernov trg 1, 1000 Ljubljana": the Mac's own detector only knows addresses laid out the American way.
        if let european = europeanAddress(in: flat), significant((flat as NSString).substring(with: european.range)) * 10 >= significant(flat) * 6,
           mainMatch(in: flat)?.resultType != .address {
            return Catch(message: Quips.verb() + " an address", tip: european.short, action: maps(flat))
        }
        // A short note with a date in it ("Lunch with Ana on 22 December at 12:30") is an event, even though
        // the date is only half of it.
        guard let match = mainMatch(in: flat) ?? (flat.count <= 80 ? dateMatch(in: flat) : nil) else { return nil }
        switch match.resultType {
        case .link:
            guard let url = match.url, url.scheme?.lowercased() == "mailto" else { return nil }
            let address = String(url.absoluteString.dropFirst("mailto:".count))
            return Catch(message: Quips.verb() + " an email address", tip: address, action: open(url, title: "Email"))
        case .phoneNumber:
            guard let number = match.phoneNumber, let url = phoneURL(number) else { return nil }
            return Catch(message: Quips.verb() + " a phone number", tip: number, action: open(url, title: "Call"))
        case .address:
            let address = (flat as NSString).substring(with: match.range)
            return Catch(message: Quips.verb() + " an address", tip: shortAddress(match) ?? address, action: maps(address))
        case .date:
            guard let date = match.date else { return nil }
            let rest = eventTitle(flat, without: match.range)
            let when = describe(date, timed: hasTime(match, in: flat))
            return Catch(message: Quips.verb() + " a date", tip: rest.isEmpty ? when : rest + " · " + when,
                         action: calendar(date, duration: match.duration, timed: hasTime(match, in: flat), title: rest))
        default:
            return nil
        }
    }

    /// For a longer snip: a button for the first email address, phone number, address or date in it.
    static func firstAction(in text: String) -> Toast.Action? {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard let detector else { return nil }
        let matches = detector.matches(in: flat, range: NSRange(flat.startIndex..., in: flat))
        if let mail = matches.compactMap(\.url).first(where: { $0.scheme?.lowercased() == "mailto" }) { return open(mail, title: "Email") }
        if let phone = matches.compactMap(\.phoneNumber).compactMap(phoneURL).first { return open(phone, title: "Call") }
        if let address = matches.first(where: { $0.resultType == .address }) {
            return maps((flat as NSString).substring(with: address.range))
        }
        if let european = europeanAddress(in: text) {
            return maps((text as NSString).substring(with: european.range).replacingOccurrences(of: "\n", with: ", "))
        }
        if let date = matches.first(where: { $0.resultType == .date }), let when = date.date {
            // A short note ("Dinner with Sam on Friday at 7pm"): the rest of it names the event.
            let rest = flat.count <= 80 ? eventTitle(flat, without: date.range) : ""
            return calendar(when, duration: date.duration, timed: hasTime(date, in: flat), title: rest)
        }
        return nil
    }

    // MARK: - Detecting

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue
        | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
        | NSTextCheckingResult.CheckingType.address.rawValue
        | NSTextCheckingResult.CheckingType.date.rawValue)

    /// The one match that covers most of the snip: at least 60% of its letters and digits.
    private static func mainMatch(in text: String) -> NSTextCheckingResult? {
        guard let detector else { return nil }
        let all = NSRange(text.startIndex..., in: text)
        let total = significant(text)
        guard total > 0 else { return nil }
        return detector.matches(in: text, range: all)
            .filter { $0.resultType != .link || $0.url?.scheme?.lowercased() == "mailto" }
            .max { $0.range.length < $1.range.length }
            .flatMap { significant((text as NSString).substring(with: $0.range)) * 10 >= total * 6 ? $0 : nil }
    }

    private static func dateMatch(in text: String) -> NSTextCheckingResult? {
        detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).first { $0.resultType == .date }
    }

    /// Street and house number, then postcode and town, the way most of Europe writes it:
    /// "Prešernov trg 1, 1000 Ljubljana", "Damrak 1, 1012 LG Amsterdam", "Titova cesta 2/4, SI-2000 Maribor".
    private static let europeanPattern = try? NSRegularExpression(pattern:
        #"(?<![\p{L}\d])(\p{L}[\p{L}\p{M}.'’\- ]{0,40}?\s\d{1,4}[a-zA-Z]?(?:/\d{1,4})?)[ \t]*(?:,|\n|[ \t])[ \t]*((?:[A-Z]{1,2}[- ])?\d{4,5}(?:[ ]?[A-Z]{2}(?=[ \t]))?)[ \t]+(\p{Lu}[\p{L}\p{M}'’\-]+(?:[ \-]\p{Lu}[\p{L}\p{M}'’\-]*){0,3})(?:[ \t]*,[ \t]*\p{Lu}\p{L}+)?(?=$|[\s,.;)])"#)

    static func europeanAddress(in text: String) -> (range: NSRange, short: String)? {
        guard let match = europeanPattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let ns = text as NSString
        return (match.range, ns.substring(with: match.range(at: 1)) + ", " + ns.substring(with: match.range(at: 3)))
    }

    /// A place and its country on their own, the way a photo or a travel post tags it: "Duinbergen, Belgium",
    /// "📍 Knokke-Heist, Belgium", "São Paulo, Brazil", or stacked like a travel title, the town over the country
    /// ("Duinbergen\nBelgium", with or without a pin line above it). Returns "Place, Country" without the pin.
    /// Strict on purpose, so "Thanks, Anna" or "Hello\nWorld" stay plain text: no digits, one to four capitalised
    /// words, then a country Copycrab knows by name (in English or in the Mac's language).
    static func place(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 50 else { return nil }
        var lines = trimmed.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // A pin on a line of its own: Vision mostly drops it, but it can come back as a stray character or two.
        if lines.count > 1, isPinJunk(lines[0]) { lines.removeFirst() }
        guard !lines.joined().contains(where: \.isNumber) else { return nil }
        switch lines.count {
        case 1:
            return commaPlace(lines[0]) ?? spacedPlace(lines[0])
        case 2:
            // Stacked: the place on the first line, its country alone on the second.
            guard !lines[0].contains(","), !lines[1].contains(",") else { return nil }
            return place(letters(lines[0]), letters(withoutPin(lines[1])), loose: true)
        default:
            return nil
        }
    }

    /// What to copy for a pinch that is a place: the text as it would be copied, less any reader noise around it,
    /// a pin line read as a stray character and stray punctuation at the end of a line ("Belgium-").
    /// Anything that isn't a place is returned as it is.
    static func placeCopy(_ text: String) -> String {
        guard place(in: text) != nil else { return text }
        var lines = text.components(separatedBy: "\n")
        if lines.count > 1, isPinJunk(lines[0].trimmingCharacters(in: .whitespaces)) { lines.removeFirst() }
        // The same, with the lines joined: "Q Duinbergen Belgium". (A pin typed in front of "Place, Country" is the text's own.)
        if lines.count == 1, !lines[0].contains(","), let first = lines[0].split(separator: " ").first, isPinJunk(String(first)),
           place(in: String(lines[0].dropFirst(first.count))) != nil {
            lines[0] = String(lines[0].dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
        }
        // A pin in front of the country, read as a letter ("T BELGIUM").
        if lines.count > 1 { lines[lines.count - 1] = withoutPin(lines[lines.count - 1]) }
        // A dash or colon the reader added at the end of a line ("Duinbergen-", "Belgium:"). A full stop stays ("D.C.").
        lines = lines.map { String($0.reversed().drop { "-–—:;•·_| ".contains($0) }.reversed()) }
        return lines.joined(separator: "\n")
    }

    /// "Duinbergen, Belgium" on one line.
    private static func commaPlace(_ line: String) -> String? {
        let parts = letters(line).split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return place(parts[0].trimmingCharacters(in: .whitespaces), parts[1].trimmingCharacters(in: .whitespaces), loose: false)
    }

    /// "Duinbergen Belgium": a stacked title whose lines were joined. Four words at most, the last one to three
    /// of them a country; a country on its own ("Papua New Guinea") isn't a place and its country.
    private static func spacedPlace(_ line: String) -> String? {
        guard !line.contains(",") else { return nil }
        var words = letters(line).split(separator: " ").map(String.init)
        if words.count > 2, isPinJunk(words[0]) { words.removeFirst() }
        guard (2...4).contains(words.count), !countries.contains(normalised(words.joined(separator: " "))) else { return nil }
        for k in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            let country = words.suffix(k).joined(separator: " ")
            if countries.contains(normalised(country)) {
                return place(words.dropLast(k).joined(separator: " "), country, loose: true)
            }
        }
        return nil
    }

    /// Checks the two halves. `loose` is for the forms without a comma, where more two-word phrases look like a
    /// place: "Visit Belgium", "Air France", "New Mexico".
    private static func place(_ name: String, _ country: String, loose: Bool) -> String? {
        guard name.range(of: #"^\p{Lu}[\p{L}\p{M}'’.]*(?:[ \-]\p{Lu}[\p{L}\p{M}'’.]*|[ \-](?:de|da|do|dos|das|del|la|le|sur|am|an|im|op|aan|of)){0,3}$"#,
                                 options: .regularExpression) != nil,
              countries.contains(normalised(country)),
              // "Thanks, Chad" and "Hi, Jordan" are people.
              !notPlaces.contains(normalised(name)) else { return nil }
        if loose {
            let first = normalised(String(name.split(separator: " ").first ?? ""))
            guard !looseFirstWords.contains(first), !looseNames.contains(normalised(name)) else { return nil }
        }
        // A country set in capitals, the way a title often does ("BELGIUM"), is written the usual way in the tip.
        // Short ones stay as they are ("USA", "UK").
        let shown = country.count > 3 && country == country.uppercased() ? country.capitalized : country
        return name + ", " + shown
    }

    /// A line or word that is only the pin as the reader saw it: one or two characters with no letter in them
    /// (the emoji itself, "•", "@"), or the round pin head read as a letter.
    private static func isPinJunk(_ s: String) -> Bool {
        (1...2).contains(s.count) && !s.contains(where: \.isLetter) || ["Q", "O", "o"].contains(s)
    }

    /// A country line with a small pin in front of it ("📍 BELGIUM"), where the reader saw the pin as one character
    /// of its own, a letter included ("T BELGIUM", "† BELGIUM", "•BELGIUM"): the country alone. A real pin (the emoji) is the
    /// text's own and stays. Anything else as it is.
    private static func withoutPin(_ line: String) -> String {
        // Read glued on and not a letter: "•BELGIUM".
        if let first = line.first, !first.isLetter, !first.unicodeScalars.contains(where: \.properties.isEmojiPresentation),
           countries.contains(normalised(letters(line))) { return letters(line) }
        let words = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard words.count == 2, words[0].count == 1, !words[0].unicodeScalars.contains(where: \.properties.isEmojiPresentation),
              countries.contains(normalised(letters(words[1]))) else { return line }
        return words[1]
    }

    /// Leading and trailing characters that aren't letters (a pin, stray punctuation) aren't part of the place.
    private static func letters(_ s: String) -> String {
        String(s.drop { !$0.isLetter }.reversed().drop { !$0.isLetter }.reversed())
    }

    private static let looseFirstWords: Set<String> = ["visit", "discover", "explore", "travel", "air", "team", "radio",
                                                       "made", "greetings", "welcome", "hello", "hi", "thanks", "love"]
    private static let looseNames: Set<String> = ["new", "north", "south", "east", "west", "upper", "lower", "central",
                                                  "little", "great", "old", "greater", "northern", "southern"]

    private static let notPlaces: Set<String> = ["hi", "hello", "hey", "thanks", "thank you", "cheers", "dear", "bye", "love",
                                                 "regards", "best", "yes", "no", "ok", "okay", "sorry", "please", "welcome",
                                                 "congrats", "congratulations", "morning", "good morning", "goodbye", "go"]

    private static func normalised(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
    }

    /// Every country's name in English, in the Mac's own language and in a handful of other European ones
    /// ("België", "Deutschland", "España"), plus the short forms people write.
    private static let countries: Set<String> = {
        let english = Locale(identifier: "en")
        var names: Set<String> = ["usa", "us", "uk", "uae", "holland", "the netherlands", "england", "scotland", "wales",
                                  "northern ireland", "czech republic", "america", "united states of america", "south korea",
                                  "north korea", "ivory coast", "vatican", "russia", "turkey", "turkiye", "türkiye"]
        for region in Locale.Region.isoRegions where region.subRegions.isEmpty && region.identifier.count == 2 {
            for locale in [english, Locale.current] + ["nl", "fr", "de", "es", "it", "pt", "sl"].map(Locale.init(identifier:)) {
                guard let name = locale.localizedString(forRegionCode: region.identifier) else { continue }
                names.insert(normalised(name))
                // "Bosnia & Herzegovina" is also written with "and"; "Congo - Kinshasa" also as plain "Congo".
                names.insert(normalised(name.replacingOccurrences(of: "&", with: "and")))
                if let short = name.components(separatedBy: " - ").first, short != name { names.insert(normalised(short)) }
            }
        }
        return names.map(normalised).reduce(into: Set()) { $0.insert($1) }
    }()

    private static func significant(_ s: String) -> Int { s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count }

    /// "#FF6B4A", "#f60" or "FF6B4A" on its own: the colour.
    static func colour(in text: String) -> Catch? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasHash = trimmed.hasPrefix("#")
        let hex = hasHash ? String(trimmed.dropFirst()) : trimmed
        guard hex.allSatisfy(\.isHexDigit), hex.count == 6 || (hasHash && hex.count == 3),
              hasHash || hex.contains(where: \.isLetter) && hex.contains(where: \.isNumber) else { return nil }
        let full = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
        guard let value = UInt32(full, radix: 16) else { return nil }
        let colour = NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                             blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        return Catch(message: Quips.verb() + " a colour", tip: "#" + full.uppercased(), swatch: colour)
    }

    /// The words around the date, as the event's name: "Lunch with Ana on 22 December at 12:30" → "Lunch with Ana".
    /// Little linking words left dangling where the date was ("on", "at", "from"…) go too.
    static func eventTitle(_ text: String, without dateRange: NSRange) -> String {
        let ns = text as NSString
        let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        let linking: Set<String> = ["on", "at", "from", "for", "by", "until", "till", "is", "starts", "the", "this", "next",
                                    "op", "om", "van", "tot", "le", "am", "um", "el", "-", "–", "—", "@"]
        var before = ns.substring(to: dateRange.location).split(separator: " ").map(String.init)
        while let last = before.last, linking.contains(last.lowercased().trimmingCharacters(in: trim)) || last.trimmingCharacters(in: trim).isEmpty { before.removeLast() }
        var after = ns.substring(from: NSMaxRange(dateRange)).split(separator: " ").map(String.init)
        while let first = after.first, linking.contains(first.lowercased().trimmingCharacters(in: trim)) || first.trimmingCharacters(in: trim).isEmpty { after.removeFirst() }
        let title = (before + after).joined(separator: " ").trimmingCharacters(in: trim)
        return title.count > 60 ? String(title.prefix(59)) + "…" : title
    }

    private static func hasTime(_ match: NSTextCheckingResult, in text: String) -> Bool {
        (text as NSString).substring(with: match.range).contains(where: { $0 == ":" })
            || (text as NSString).substring(with: match.range).range(of: #"\d\s?(am|pm)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func phoneURL(_ number: String) -> URL? {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        return digits.count >= 6 ? URL(string: "tel:" + digits) : nil
    }

    private static func shortAddress(_ match: NSTextCheckingResult) -> String? {
        guard let parts = match.addressComponents else { return nil }
        let line = [parts[.street], parts[.city]].compactMap { $0 }.joined(separator: ", ")
        return line.isEmpty ? nil : line
    }

    private static func describe(_ date: Date, timed: Bool) -> String {
        date.formatted(timed ? .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
                             : .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    // MARK: - Buttons

    private static func open(_ url: URL, title: String) -> Toast.Action {
        Toast.Action(title: title) { NSWorkspace.shared.open(url); return "Opened ✓" }
    }

    private static func maps(_ address: String) -> Toast.Action {
        var parts = URLComponents(string: "https://maps.apple.com/")!
        parts.queryItems = [URLQueryItem(name: "q", value: address)]
        return open(parts.url!, title: "Open in Maps")
    }

    /// Add to Calendar: an event file Calendar opens itself, so Copycrab needs no calendar access.
    private static func calendar(_ date: Date, duration: TimeInterval, timed: Bool, title: String) -> Toast.Action {
        Toast.Action(title: "Add to Calendar") {
            let stamp = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().time(includingFractionalSeconds: false)
                .dateSeparator(.omitted).timeSeparator(.omitted)
            let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.omitted)
            func utc(_ d: Date) -> String { let t = d.formatted(stamp); return t.hasSuffix("Z") ? t : t + "Z" }
            let start = timed ? "DTSTART:" + utc(date)
                              : "DTSTART;VALUE=DATE:" + date.formatted(day)
            let endDate = timed ? date.addingTimeInterval(duration > 0 ? duration : 3600) : date.addingTimeInterval(86_400)
            let end = timed ? "DTEND:" + utc(endDate) : "DTEND;VALUE=DATE:" + endDate.formatted(day)
            let summary = (title.isEmpty ? "New event" : title)
                .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ";", with: "\\;")
            let ics = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Copycrab//EN", "BEGIN:VEVENT",
                       "UID:\(UUID().uuidString)@copycrab", "DTSTAMP:" + utc(Date.now), start, end,
                       "SUMMARY:" + summary, "END:VEVENT", "END:VCALENDAR"].joined(separator: "\r\n")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Copycrab event.ics")
            do {
                try ics.write(to: file, atomically: true, encoding: .utf8)
                NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Calendar.app"),
                                        configuration: NSWorkspace.OpenConfiguration())
                return "Opened in Calendar ✓"
            } catch {
                return "Couldn't make the event"
            }
        }
    }

    // MARK: - Totals

    /// Every line is a number (a price, an amount): their total, written the way the snip writes numbers.
    /// "Total 1,284.50". Nil for fewer than two numbers, or anything that isn't only numbers.
    static func total(of text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }
        var sum = Decimal(0), decimals = 0, commaDecimal: Bool?, currency: String?, mixedCurrency = false, after = false
        for line in lines {
            guard let number = parse(line) else { return nil }
            sum += number.value
            decimals = max(decimals, number.decimals)
            if let comma = number.commaDecimal {
                if let seen = commaDecimal, seen != comma { return nil }
                commaDecimal = comma
            }
            if let symbol = number.currency {
                if let seen = currency, seen != symbol { mixedCurrency = true }
                currency = symbol
                after = number.currencyAfter
            }
        }
        let style = Decimal.FormatStyle(locale: Locale(identifier: commaDecimal == true ? "de_DE" : "en_US"))
            .precision(.fractionLength(decimals))
        let amount = sum.formatted(style)
        guard let currency, !mixedCurrency else { return "Total " + amount }
        return "Total " + (after ? amount + " " + currency : currency + amount)
    }

    private struct Number { var value: Decimal; var decimals: Int; var commaDecimal: Bool?; var currency: String?; var currencyAfter = false }

    private static let numberPattern = try! NSRegularExpression(pattern:
        #"^([-−+]?)\s*([$€£¥₹])?\s*([-−+]?)(\d{1,3}(?:([.,' ])\d{3})*|\d+)(?:([.,])(\d{1,2}))?\s*([$€£¥₹]|EUR|USD|GBP)?$"#)

    private static func parse(_ line: String) -> Number? {
        let range = NSRange(line.startIndex..., in: line)
        guard let m = numberPattern.firstMatch(in: line, range: range) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: line).map { String(line[$0]) } }
        let whole = group(4) ?? "", grouping = group(5), decimalMark = group(6), fraction = group(7) ?? ""
        if let grouping, grouping == decimalMark { return nil }
        let digits: String = whole.filter(\.isNumber)
        let written: String = fraction.isEmpty ? digits : digits + "." + fraction
        guard let value = Decimal(string: written) else { return nil }
        let signs: [String] = [group(1) ?? "", group(3) ?? ""]
        let negative = signs.contains("-") || signs.contains("−")
        var comma: Bool?
        if let decimalMark { comma = decimalMark == "," } else if grouping == "." { comma = true } else if grouping == "," { comma = false }
        let symbols = ["EUR": "€", "USD": "$", "GBP": "£"]
        let currency = (group(2) ?? group(8)).map { symbols[$0] ?? $0 }
        return Number(value: negative ? -value : value, decimals: fraction.count, commaDecimal: comma, currency: currency,
                      currencyAfter: group(2) == nil && group(8) != nil)
    }
}
