import AppKit

/// Release notes as text, before the app reads them: from an appcast item,
/// or from the page of a release's notes link. `Updates` reads Markdown and
/// plain text at once. It reads HTML only when the details show the notes,
/// because the HTML reader uses WebKit on the main thread, and its first
/// page takes about a third of a second.
struct UnreadNotes: Equatable, Sendable {
    var text: String
    /// "markdown", "plain-text" or "html", in any letter case. Sparkle reads
    /// notes with no format as HTML.
    var format: String?

    /// Notes with text, or nil for no text or only white space.
    init?(_ text: String?, format: String?) {
        guard let text, !text.allSatisfy(\.isWhitespace) else { return nil }
        self.text = text
        self.format = format
    }

    /// Notes from the page of a release's notes link: its data as text in
    /// the page's encoding, or in UTF-8 when the page names no encoding that
    /// the app knows. A byte order mark is not text. An HTML or XHTML page
    /// is HTML, and any other page is Markdown. A MIME type can be in any
    /// letter case. Nil when the data is not text in that encoding, or has
    /// no text.
    init?(data: Data, url: URL, textEncodingName: String?, mimeType: String?) {
        let encoding = textEncodingName.flatMap { name -> String.Encoding? in
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard encoding != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        }
        guard var text = String(data: data, encoding: encoding ?? .utf8) else { return nil }
        // Foundation drops the mark of UTF-8, and keeps the mark of UTF-16
        // whose name gives the byte order.
        if text.unicodeScalars.first == "\u{FEFF}" {
            text.unicodeScalars.removeFirst()
        }

        let type = mimeType?.lowercased() ?? ""
        let isHTML =
            type.hasPrefix("text/html") || type.hasPrefix("application/xhtml+xml")
            || ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased())
        self.init(text, format: isHTML ? "html" : "markdown")
    }

    /// Whether the notes are HTML, which takes WebKit to read.
    var isHTML: Bool {
        !["markdown", "plain-text"].contains(format?.lowercased())
    }

    /// The notes, or nil when they have no title and no section. HTML reads
    /// on the main thread.
    func read() -> ReleaseNotes? {
        ReleaseNotes(text, format: format)
    }
}

extension ReleaseNotes {
    /// Notes in a format of an appcast: Markdown and plain text as they are,
    /// and HTML as its text, with each paragraph and each item of a list an
    /// item. Sparkle reads notes with no format as HTML. The name of a
    /// format can be in any letter case. Nil when there is no text. HTML
    /// reads on the main thread.
    init?(_ text: String?, format: String?) {
        guard let text, !text.allSatisfy(\.isWhitespace) else { return nil }
        let notes: ReleaseNotes
        switch format?.lowercased() {
            case "markdown", "plain-text":
                notes = ReleaseNotes(markdown: text)
            default:
                let html = try? NSAttributedString(
                    data: Data(text.utf8),
                    options: [
                        .documentType: NSAttributedString.DocumentType.html,
                        .characterEncoding: String.Encoding.utf8.rawValue,
                    ],
                    documentAttributes: nil
                )
                notes = ReleaseNotes(markdown: html.map(Self.markdown) ?? text)
        }
        guard notes.title != nil || !notes.sections.isEmpty else { return nil }
        self = notes
    }

    /// The text of HTML notes as Markdown list items: each paragraph, and
    /// each item of a list, is an item with its text as it is. The HTML
    /// reader writes an item of a list as a tab, a marker and a tab, and the
    /// marker can be any text: `•`, `◦` and `▪` for lists in lists, and a
    /// number with no period for a numbered list. It writes `<br>` as a line
    /// separator, and the lines of an item join with a space.
    private static func markdown(_ html: NSAttributedString) -> String {
        let text = html.string as NSString
        var lines: [String] = []
        text.enumerateSubstrings(
            in: NSRange(location: 0, length: text.length),
            options: .byParagraphs
        ) { paragraph, range, _, _ in
            guard let paragraph, range.length > 0 else { return }
            var item = Substring(paragraph)
            let style = html.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
            if let style = style as? NSParagraphStyle, !style.textLists.isEmpty {
                item = item.drop { $0 == "\t" }
                if let tab = item.firstIndex(of: "\t"),
                    !item[..<tab].contains(where: \.isWhitespace)
                {
                    item = item[item.index(after: tab)...]
                }
            }
            let line = withoutObjects(
                item.split(whereSeparator: \.isNewline).joined(separator: " ")
            )
            if !line.allSatisfy(\.isWhitespace) {
                lines.append("- " + line)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// `line` with no images. The HTML reader writes each image, and each
    /// other object that is not text, as U+FFFC, which shows as a box. A
    /// run of white space and objects becomes one space, so that the words
    /// on each side of an image stay apart.
    static func withoutObjects(_ line: String) -> String {
        guard line.unicodeScalars.contains("\u{FFFC}") else { return line }
        return line.replacing(
            /[\s\x{FFFC}]*\x{FFFC}[\s\x{FFFC}]*/.matchingSemantics(.unicodeScalar),
            with: " "
        )
    }
}

extension URL {
    /// Whether the app opens this link from an update: a web page or an
    /// email address, with the scheme in any letter case. The links come
    /// from the update feed, and another link could open a file or an app.
    var isWebOrMailLink: Bool {
        ["http", "https", "mailto"].contains(scheme?.lowercased() ?? "")
    }
}
