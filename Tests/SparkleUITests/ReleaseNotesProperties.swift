import HegelTesting
import Testing
import SparkleUI

@Suite(.hegel)
struct ReleaseNotesProperties {
    /// Notes written in the form of `release.md` read back as they were
    /// written: the same title, sections and items. That holds with any list
    /// marker followed by a space or a tab, blank lines, white space at the
    /// ends of lines, CRLF line ends and items that go on over a second,
    /// indented line. A section's heading can be of level 2 or 3, or of
    /// level 1 after the first line.
    @Test
    func writtenNotesReadBack() throws {
        try property(
            reaching: [
                "title", "untitled section", "empty section", "continued item", "CRLF",
                "level 1 section",
            ]
        ) { tc in
            let notes = try tc.draw(.releaseNotes, named: "notes")
            let crlf = try tc.draw(.bool(), named: "crlf")
            let newline = crlf ? "\r\n" : "\n"
            if crlf { try tc.event("CRLF") }

            var lines: [String] = []
            func blankLines() throws {
                let blanks = try tc.draw(
                    .element(of: [[], [""], ["", "  "], ["\t"]]),
                    named: "blanks"
                )
                lines += blanks
            }
            func trailing() throws -> String {
                try tc.draw(.element(of: ["", "", " ", "  ", "\t"]), named: "trailing")
            }

            if let title = notes.title {
                lines.append("# \(title)" + (try trailing()))
                try tc.event("title")
            }
            for section in notes.sections {
                try blankLines()
                if let title = section.title {
                    let levels =
                        lines.contains { !$0.allSatisfy(\.isWhitespace) }
                        ? ["##", "###", "#"] : ["##", "###"]
                    let marker = try tc.draw(.element(of: levels), named: "heading")
                    if marker == "#" { try tc.event("level 1 section") }
                    lines.append("\(marker) \(title)" + (try trailing()))
                } else {
                    try tc.event("untitled section")
                }
                if section.items.isEmpty { try tc.event("empty section") }
                for item in section.items {
                    lines += try listItem(item, tc, trailing: trailing)
                }
            }
            try blankLines()

            #expect(ReleaseNotes(markdown: lines.joined(separator: newline)) == notes)
        }
    }

    /// The lines of a list item: a marker of any kind, and sometimes a second,
    /// indented line.
    private func listItem(_ item: String, _ tc: TestCase, trailing: () throws -> String) throws
        -> [String]
    {
        let marker = try tc.draw(.element(of: ["-", "*", "+", "•", "1.", "12."]), named: "marker")
        let gap = try tc.draw(.element(of: [" ", " ", "\t"]), named: "gap")
        let indent = try tc.draw(.element(of: ["", "", "  "]), named: "indent")
        let splits = continuationSplits(item)
        let splitIndex =
            splits.isEmpty
            ? nil : try tc.draw(.optional(.int(in: 0..<splits.count)), named: "split")
        guard let split = splitIndex.map({ splits[$0] }) else {
            return ["\(indent)\(marker)\(gap)\(item)" + (try trailing())]
        }
        try tc.event("continued item")
        return [
            "\(indent)\(marker)\(gap)\(item[..<split])" + (try trailing()),
            "    \(item[item.index(after: split)...])" + (try trailing()),
        ]
    }

    /// Any text gives notes, and every title and item in them is a line of
    /// text with no white space at its ends. Only the first section can have
    /// no title.
    @Test
    func anyTextGivesTidyNotes() throws {
        try property { tc in
            let text = try tc.draw(
                .oneOf(
                    .string(count: 0...200),
                    Gen<[String]>.array(
                        of: .oneOf(.markdownLine, .string(count: 0...20)),
                        count: 0...12
                    )
                    .map { $0.joined(separator: "\n") }
                ),
                named: "text"
            )
            let notes = ReleaseNotes(markdown: text)

            let texts =
                [notes.title].compactMap { $0 }
                + notes.sections.compactMap(\.title)
                + notes.sections.flatMap(\.items)
            for line in texts {
                #expect(!line.isEmpty)
                #expect(line.first?.isWhitespace == false && line.last?.isWhitespace == false)
                let hasLineBreak = line.contains(where: \.isNewline)
                #expect(!hasLineBreak)
            }
            #expect(notes.sections.dropFirst().allSatisfy { $0.title != nil })
            #expect(notes.sections.allSatisfy { $0.title != nil || !$0.items.isEmpty })
        }
    }
}

@Suite
struct ReleaseNotesExamples {
    /// The notes of Wool 1.2.1, shortened, read as their sections and items.
    @Test
    func wool121() {
        let notes = ReleaseNotes(
            markdown: """
                # What is new in Wool since 1.1.0

                ## ✨ New features

                - Wool updates itself: it checks for updates on its own, and Check for Updates… in the menu checks now
                - A new app icon

                ## 🐛 Fixes

                - Finder and the update notice show the version 1.2.1. Wool 1.2.0 showed 1.1.0

                ## Changes to know about

                - A deep link with a state that Wool does not know, such as `wool://toggle-lock/of`, does nothing

                """
        )

        #expect(notes.title == "What is new in Wool since 1.1.0")
        #expect(
            notes.sections.map(\.title) == ["✨ New features", "🐛 Fixes", "Changes to know about"]
        )
        #expect(notes.sections.map(\.items.count) == [2, 1, 1])
        #expect(notes.sections[2].items[0].contains("`wool://toggle-lock/of`"))
    }

    /// A nested list, as in the notes of Plays, gives one flat list.
    @Test
    func nestedListIsFlat() {
        let notes = ReleaseNotes(
            markdown: """
                ## For scripts

                - New commands:
                  - `block.video.set_upscaling`
                  - `block.subtitles.sync`
                """
        )

        #expect(notes.title == nil)
        #expect(
            notes.sections == [
                .init(
                    title: "For scripts",
                    items: [
                        "New commands:", "`block.video.set_upscaling`", "`block.subtitles.sync`",
                    ]
                )
            ]
        )
    }

    /// Text with no headings is one section with no title.
    @Test
    func plainText() {
        let notes = ReleaseNotes(markdown: "Small fixes.\n\nFaster locks.")
        #expect(
            notes
                == ReleaseNotes(
                    title: nil,
                    sections: [.init(title: nil, items: ["Small fixes.", "Faster locks."])]
                )
        )
    }
}

/// The places where an item can go on to a second line: a single space with
/// a letter after it and no white space before it.
private func continuationSplits(_ item: String) -> [String.Index] {
    item.indices.filter { index in
        guard item[index] == " ", index > item.startIndex else { return false }
        let after = item.index(after: index)
        return after < item.endIndex && item[after].isLetter
            && !item[item.index(before: index)].isWhitespace
    }
}

extension Gen where Value == String {
    /// A line of text that the reader keeps as it is: no line break, and no
    /// white space at its ends. A space before or after it stays a character
    /// of its own: the line does not start with a combining accent, which
    /// joins the space of a list marker, or end with a character that joins
    /// the space after it. Some lines look like headings or list items.
    static var noteText: Gen<String> {
        Gen.oneOf(
            .element(of: [
                "Fixes", "✨ New features", "`wool://toggle-lock/of`", "- nested", "# hash",
                "1. one", "two  spaces", "Wool's menu", "Privacy & Security → Accessibility",
            ]),
            .string(count: 1...24)
        ).map { text in
            var line = Substring(String(text.filter { !$0.isNewline }))
            while let first = line.first, first.isWhitespace || (" " + line).count != line.count + 1
            {
                line = line.dropFirst()
            }
            while let last = line.last, last.isWhitespace || (line + " ").count != line.count + 1 {
                line = line.dropLast()
            }
            return line.isEmpty ? "x" : String(line)
        }
    }

    /// A line as it can be in notes: a heading, a list item, text or blank.
    static var markdownLine: Gen<String> {
        Gen.oneOf(
            noteText.map { "# \($0)" },
            noteText.map { "## \($0)" },
            noteText.map { "### \($0)" },
            noteText.map { "- \($0)" },
            noteText.map { "  - \($0)" },
            noteText.map { "    \($0)" },
            noteText,
            .element(of: ["", "#", "##", "-", "- ", "1.", "   ", "#no space"])
        )
    }
}

extension Gen where Value == ReleaseNotes {
    /// Notes in the form of `release.md`. Only the first section can have no
    /// title, and a section with no title has items.
    static var releaseNotes: Gen<ReleaseNotes> {
        let items = Gen<[String]>.array(of: .noteText, count: 0...4)
        let sections = Gen<[ReleaseNotes.Section]>.array(
            of: Gen<String>.noteText.zip(items) { ReleaseNotes.Section(title: $0, items: $1) },
            count: 0...4
        )
        let untitled = Gen<[String]>.array(of: .noteText, count: 1...3)
        return Hegel.zip(.optional(.noteText), .optional(untitled), sections).map {
            title,
            untitled,
            sections in
            ReleaseNotes(
                title: title,
                sections: (untitled.map { [ReleaseNotes.Section(title: nil, items: $0)] } ?? [])
                    + sections
            )
        }
    }
}
