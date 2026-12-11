import AppKit

enum Clipboard {
    /// Set for a ⌥ secret pinch: everything written is also marked with the standard "concealed" type,
    /// which clipboard managers (Raycast, Alfred, Paste, Maccy…) respect by not keeping it.
    @MainActor static var concealed = false
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    @MainActor private static func markIfConcealed(_ pasteboard: NSPasteboard) {
        guard concealed else { return }
        pasteboard.addTypes([concealedType], owner: nil)
        pasteboard.setData(Data(), forType: concealedType)
    }

    /// Puts a plain string on the clipboard (a cleaned-up web address, for instance).
    @MainActor
    static func write(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        markIfConcealed(.general)
    }

    /// Puts plain text on the clipboard, plus a rich version when there's a list or a table,
    /// so each app picks the best format it understands.
    @MainActor
    static func write(_ result: StructuredText, lineBreaks: LineBreaks) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        let plain = result.plainText(lineBreaks: lineBreaks)
        // One line is plain text only: a rich list would put the line breaks back.
        guard result.needsRichText, lineBreaks != .join else {
            pasteboard.setString(plain, forType: .string)
            markIfConcealed(pasteboard)
            return
        }

        let html = result.html(lineBreaks: lineBreaks)
        var types: [NSPasteboard.PasteboardType] = [.string, .html]
        let rtf = rtfData(fromHTML: html)
        if rtf != nil { types.insert(.rtf, at: 0) }

        pasteboard.declareTypes(types, owner: nil)
        if let rtf { pasteboard.setData(rtf, forType: .rtf) }
        pasteboard.setString(html, forType: .html)
        pasteboard.setString(plain, forType: .string)
        markIfConcealed(pasteboard)
    }

    /// The first list or table copied after a launch waits about half a second while macOS starts its
    /// HTML reader. Starting it once, a few seconds after launch, takes that wait off the first pinch.
    @MainActor
    static func warmUp() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let started = Date.now
            _ = rtfData(fromHTML: "<ol><li>Crabs</li><li>walk sideways</li></ol>")
            Timing.note("rich text warmed up", since: started)
        }
    }

    @MainActor
    private static func rtfData(fromHTML html: String) -> Data? {
        guard let data = html.data(using: .utf8),
              let attributed = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.html,
                          .characterEncoding: String.Encoding.utf8.rawValue],
                documentAttributes: nil
              )
        else { return nil }
        return try? attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }
}
