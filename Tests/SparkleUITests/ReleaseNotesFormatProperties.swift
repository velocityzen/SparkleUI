import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// The notes that come as HTML, from an appcast or from a page.
@Suite(.hegel)
@MainActor
struct HTMLReleaseNotesProperties {
    /// A list reads the same items in HTML as in Markdown, also when it is
    /// numbered and when it has lists in its items, down to three levels.
    @Test
    func htmlListsReadAsTheirMarkdown() throws {
        try property(
            examples: [
                // The HTML reader writes a numbered item as "\t1\t0".
                ["list": NotesList(isNumbered: true, items: [.init(text: "0", items: [])])],
                // It writes an item of a list in a list as "\t◦\tb".
                [
                    "list": NotesList(
                        isNumbered: false,
                        items: [.init(text: "a", items: [.init(text: "b", items: [])])]
                    )
                ],
                // And one a level deeper as "\t▪\tc".
                [
                    "list": NotesList(
                        isNumbered: false,
                        items: [
                            .init(
                                text: "a",
                                items: [.init(text: "b", items: [.init(text: "c", items: [])])]
                            )
                        ]
                    )
                ],
            ],
            reaching: ["numbered", "list in a list", "three levels"]
        ) { tc in
            let list = try tc.draw(.htmlList, named: "list")
            if list.isNumbered { try tc.event("numbered") }
            if list.items.contains(where: { !$0.items.isEmpty }) { try tc.event("list in a list") }
            if list.items.contains(where: { $0.items.contains { !$0.items.isEmpty } }) {
                try tc.event("three levels")
            }
            #expect(
                ReleaseNotes(list.html, format: "html") == ReleaseNotes(markdown: list.markdown)
            )
        }
    }

    /// A page reads as HTML when it is HTML or XHTML, by its MIME type in
    /// any letter case or by the extension of its URL, and as Markdown
    /// otherwise.
    @Test
    func htmlPagesReadAsHTML() throws {
        try property(reaching: ["HTML", "Markdown"]) { tc in
            let list = try tc.draw(.htmlList, named: "list")
            let isHTML = try tc.draw(.bool(), named: "HTML page")
            try tc.event(isHTML ? "HTML" : "Markdown")
            let pages: [(mimeType: String?, path: String)] =
                isHTML
                ? [
                    ("text/html", "notes"), ("text/html; charset=utf-8", "notes.md"),
                    (nil, "notes.html"), (nil, "notes.htm"), (nil, "NOTES.HTML"),
                    ("text/html", "notes.html"), ("Text/HTML", "notes"),
                    ("application/xhtml+xml", "notes"), (nil, "notes.xhtml"),
                ]
                : [
                    ("text/plain", "notes"), ("text/markdown", "notes.md"), (nil, "notes.md"),
                    (nil, "notes"), ("text/plain; charset=utf-8", "notes.txt"),
                ]
            let (mimeType, path) = try tc.draw(.element(of: pages), named: "page")
            let text = isHTML ? list.html : list.markdown
            let url = try #require(URL(string: "https://example.com/1.3.0/\(path)"))

            #expect(
                ReleaseNotes(
                    data: Data(text.utf8),
                    url: url,
                    textEncodingName: "utf-8",
                    mimeType: mimeType
                ) == ReleaseNotes(text, format: isHTML ? "html" : "markdown")
            )
        }
    }

    /// HTML with no text gives no notes: blank paragraphs, line breaks,
    /// comments, spaces that do not break, and empty list items.
    @Test
    func htmlWithNoTextGivesNoNotes() throws {
        try property { tc in
            let space = Gen<String>.string(of: .characters(" \t\n\r\u{A0}"), count: 0...4)
            let tag = Gen<String>.element(of: ["p", "div", "li", "span", "h1"])
            let part = Gen<String>.oneOf(
                .element(of: [
                    "<p> </p>", "<br>", "<!-- notes -->", "<body></body>", "&nbsp;",
                    "<ul><li></li></ul>", "<p>\t</p>", "<div>  </div>", "<ol><li> </li></ol>",
                ]),
                Hegel.zip(tag, space).map { "<\($0)>\($1)</\($0)>" },
                space
            )
            let parts = try tc.draw(
                .array(
                    of: part,
                    count: 1...4
                ),
                named: "parts"
            )
            let format = try tc.draw(.element(of: [nil, "html", "HTML"]), named: "format")
            #expect(ReleaseNotes(parts.joined(), format: format) == nil)
        }
    }

    /// Each item of an HTML list with text is one item of the notes, with
    /// the lines that `<br>` breaks joined by a space. An empty item is not
    /// an item.
    @Test
    func htmlListItemsAreItems() throws {
        try property(reaching: ["line break", "empty item"]) { tc in
            let items = try tc.draw(
                .array(
                    of: Gen<[String]>.oneOf(.just([]), .array(of: .plainText, count: 1...3)),
                    count: 1...5
                ),
                named: "items"
            )
            if items.contains(where: { $0.count > 1 }) { try tc.event("line break") }
            if items.contains(where: \.isEmpty) { try tc.event("empty item") }
            let html =
                "<ul>" + items.map { "<li>\($0.joined(separator: "<br>"))</li>" }.joined() + "</ul>"
            let texts = items.filter { !$0.isEmpty }.map { $0.joined(separator: " ") }

            #expect(
                ReleaseNotes(html, format: "html")
                    == (texts.isEmpty
                        ? nil
                        : ReleaseNotes(title: nil, sections: [.init(title: nil, items: texts)]))
            )
        }
    }

    /// Each HTML paragraph is one item with its text as it is, also when the
    /// text starts as Markdown does, such as `# `, `1. ` or `- `.
    @Test
    func htmlParagraphsShowAsTheirText() throws {
        try property(reaching: ["Markdown look"]) { tc in
            let paragraphs = try tc.draw(
                .array(
                    of: Hegel.zip(
                        .element(of: [
                            "", "", "# ", "## ", "1. ", "2024. ", "- ", "* ", "• ", "&nbsp;", "\t",
                        ]),
                        .plainText
                    ),
                    count: 1...5
                ),
                named: "paragraphs"
            )
            let html = paragraphs.map { "<p>\($0)\($1)</p>" }.joined()
            // White space at the start of a paragraph does not show.
            let texts = paragraphs.map { ["", "&nbsp;", "\t"].contains($0) ? $1 : $0 + $1 }
            if texts.contains(where: { $0.first.map { "#-*•12".contains($0) } == true }) {
                try tc.event("Markdown look")
            }

            #expect(
                ReleaseNotes(html, format: "html")
                    == ReleaseNotes(title: nil, sections: [.init(title: nil, items: texts)])
            )
        }
    }

    /// HTML notes read the same with the format's name in any letter case,
    /// and with no format, which Sparkle reads as HTML.
    @Test
    func htmlFormatNamesInAnyCase() throws {
        try property { tc in
            let list = try tc.draw(.htmlList, named: "list")
            let format = try tc.draw(.element(of: [nil, "HTML", "Html"]), named: "format")
            #expect(
                ReleaseNotes(list.html, format: format) == ReleaseNotes(list.html, format: "html")
            )
        }
    }
}

/// The notes that come from an appcast as Markdown or plain text.
@Suite(.hegel)
struct AppcastReleaseNotesProperties {
    /// Notes from an appcast with no text, or only white space, are none.
    /// Markdown and plain text, by a format's name in any letter case, read
    /// as `ReleaseNotes(markdown:)` reads them, and are none when they have
    /// no title and no section.
    @Test
    func appcastNotesReadAsTheirFormat() throws {
        try property(reaching: ["no text", "text", "no notes in the text"]) { tc in
            let text = try tc.draw(
                .optional(
                    .oneOf(
                        .element(of: ["", " ", "\n\t", "  \r\n ", "-", "#\n- ", "1.\n\n##"]),
                        .markdownText
                    )
                ),
                named: "text"
            )
            guard let text, !text.allSatisfy(\.isWhitespace) else {
                try tc.event("no text")
                let format = try tc.draw(
                    .optional(.element(of: ["markdown", "plain-text", "html", "rtf"])),
                    named: "format"
                )
                #expect(ReleaseNotes(text, format: format) == nil)
                return
            }
            try tc.event("text")
            let format = try tc.draw(.element(of: ["markdown", "plain-text"]), named: "format")
            let spelling = try tc.draw(
                .element(of: [format, format.uppercased(), format.capitalized]),
                named: "spelling"
            )
            let notes = ReleaseNotes(markdown: text)
            let hasNotes = notes.title != nil || !notes.sections.isEmpty
            if !hasNotes { try tc.event("no notes in the text") }
            #expect(ReleaseNotes(text, format: spelling) == (hasNotes ? notes : nil))
        }
    }
}

/// The notes that come from the page of a release's notes link.
@Suite(.hegel)
struct PageReleaseNotesProperties {
    /// A page's notes are its text, read in the encoding that the page
    /// names, or in UTF-8 when it names none that the app knows. A byte
    /// order mark is not text, in any Unicode encoding.
    @Test
    func pageNotesReadInTheirEncoding() throws {
        try property(reaching: ["named encoding", "UTF-8 by default", "byte order mark"]) { tc in
            let (name, encoding) = try tc.draw(.element(of: Self.encodings), named: "encoding")
            let isUnicode = [
                .utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .utf32, .utf32LittleEndian,
                .utf32BigEndian,
            ]
            .contains(encoding)
            let text = try tc.draw(isUnicode ? .markdownText : .westernText, named: "text")
            var data = try #require(text.data(using: encoding))
            // Swift writes `.utf16` and `.utf32` with a mark, and the others
            // without.
            let marks: [String.Encoding: [UInt8]] = [
                .utf8: [0xEF, 0xBB, 0xBF], .utf16LittleEndian: [0xFF, 0xFE],
                .utf16BigEndian: [0xFE, 0xFF], .utf32LittleEndian: [0xFF, 0xFE, 0, 0],
                .utf32BigEndian: [0, 0, 0xFE, 0xFF],
            ]
            if let mark = marks[encoding],
                try tc.draw(.bool(probability: 0.3), named: "byte order mark")
            {
                try tc.event("byte order mark")
                data = Data(mark) + data
            }
            let knows = name.map { CFStringConvertIANACharSetNameToEncoding($0 as CFString) }
            try tc.event(
                knows != nil && knows != kCFStringEncodingInvalidId
                    ? "named encoding" : "UTF-8 by default"
            )

            #expect(
                ReleaseNotes(
                    data: data,
                    url: Self.url,
                    textEncodingName: name,
                    mimeType: "text/plain"
                )
                    == ReleaseNotes(markdown: text).orNone
            )
        }
    }

    /// A page that is not UTF-8, and names no other encoding, gives no notes.
    @Test
    func pageThatIsNotTextGivesNoNotes() throws {
        try property { tc in
            let before = try tc.draw(.westernText, named: "before")
            let bytes = try tc.draw(
                Gen<[UInt8]>.element(of: [
                    [0xFF], [0xC3], [0xE2, 0x82], [0xED, 0xA0, 0x80], [0xC0, 0xAF],
                ]),
                named: "bytes"
            )
            let after = try tc.draw(.westernText, named: "after")
            let name = try tc.draw(
                .element(of: [nil, "utf-8", "UTF-8", "no-such-charset"]),
                named: "name"
            )
            let data = Data(before.utf8) + Data(bytes) + Data(after.utf8)
            #expect(
                ReleaseNotes(data: data, url: Self.url, textEncodingName: name, mimeType: nil)
                    == nil
            )
        }
    }

    static let url = URL(string: "https://example.com/1.3.0/notes.md")!

    /// The names of encodings that pages give, each with the encoding that
    /// the page's bytes are in.
    static let encodings: [(String?, String.Encoding)] = [
        ("utf-8", .utf8), ("UTF-8", .utf8), ("utf-16", .utf16), ("utf-16le", .utf16LittleEndian),
        ("utf-16be", .utf16BigEndian), ("iso-8859-1", .isoLatin1), ("windows-1252", .windowsCP1252),
        ("macintosh", .macOSRoman), (nil, .utf8), ("no-such-charset", .utf8), ("", .utf8),
        ("utf-32", .utf32), ("utf-32le", .utf32LittleEndian), ("utf-32be", .utf32BigEndian),
    ]
}

/// A list in release notes, with lists in some of its items, written as HTML
/// and as Markdown.
struct NotesList: Sendable {
    struct Item: Sendable {
        var text: String
        var items: [Item]
    }

    var isNumbered: Bool
    var items: [Item]

    var html: String {
        func escaped(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(
                ">",
                with: "&gt;"
            )
        }
        func list(_ items: [Item], tag: String) -> String {
            let entries = items.map { item in
                "<li>" + escaped(item.text)
                    + (item.items.isEmpty ? "" : list(item.items, tag: "ul")) + "</li>"
            }
            return "<\(tag)>\(entries.joined())</\(tag)>"
        }
        return list(items, tag: isNumbered ? "ol" : "ul")
    }

    var markdown: String {
        func lines(_ items: [Item], depth: Int) -> [String] {
            items.flatMap { item in
                ["\(String(repeating: "  ", count: depth))- \(item.text)"]
                    + lines(item.items, depth: depth + 1)
            }
        }
        return items.enumerated()
            .flatMap { index, item in
                ["\(isNumbered ? "\(index + 1)." : "-") \(item.text)"] + lines(item.items, depth: 1)
            }
            .joined(separator: "\n")
    }
}

extension Gen where Value == NotesList {
    static var htmlList: Gen<NotesList> {
        Gen<Bool>.bool(probability: 0.3).zip(.array(of: .notesItem(levels: 3), count: 1...5)) {
            NotesList(isNumbered: $0, items: $1)
        }
    }
}

extension Gen where Value == NotesList.Item {
    /// An item of a list, with a list in it in some cases: `levels` levels
    /// of lists at most, with this item's list as the first.
    static func notesItem(levels: Int) -> Gen<NotesList.Item> {
        let items: Gen<[NotesList.Item]> =
            levels > 1
            ? .oneOf(.just([]), .array(of: notesItem(levels: levels - 1), count: 1...3)) : .just([])
        return Gen<String>.plainText.zip(items) { NotesList.Item(text: $0, items: $1) }
    }
}

extension ReleaseNotes {
    /// The notes, or nil when they have no title and no section, as the
    /// notes from an appcast or a page are.
    var orNone: ReleaseNotes? {
        title != nil || !sections.isEmpty ? self : nil
    }
}
