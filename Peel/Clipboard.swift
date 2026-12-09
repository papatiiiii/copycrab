import AppKit

enum Clipboard {
    /// Puts a plain string on the clipboard (a cleaned-up web address, for instance).
    @MainActor
    static func write(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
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
