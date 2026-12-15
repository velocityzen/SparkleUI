/// Release notes in the form of `release.md`: a `# ` title, then sections,
/// each a `## ` heading and its list items.
///
/// A heading of any other level starts a section too, as does a `# ` heading
/// after the first line of the notes. A space or a tab follows the marks of a
/// heading. A list item starts with `-`, `*`, `+`, `•` or a number and a
/// period, then a space or a tab.
///
/// The reader is lenient, because the notes come from a feed on the
/// internet. A line that is not a heading or a list item is an item too, and
/// an indented line without a list marker continues the item before it. A
/// heading or a list marker with no text is not a line of the notes. Items
/// before the first `## ` heading are in a section with no title. The items
/// keep their inline Markdown, such as `code` and links.
public struct ReleaseNotes: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var title: String?
        public var items: [String]

        public init(title: String?, items: [String]) {
            self.title = title
            self.items = items
        }
    }

    public var title: String?
    public var sections: [Section]

    public init(title: String?, sections: [Section]) {
        self.title = title
        self.sections = sections
    }

    public init(markdown: String) {
        var title: String?
        var sections: [Section] = []

        for rawLine in markdown.split(
            omittingEmptySubsequences: false,
            whereSeparator: \.isNewline
        ) {
            let line = rawLine.trimmingWhitespace()
            guard !line.isEmpty, !line.isBareMarker else { continue }

            if let (level, text) = line.heading {
                if level == 1, title == nil, sections.isEmpty {
                    title = text
                } else {
                    sections.append(Section(title: text, items: []))
                }
            } else if rawLine.first?.isWhitespace == true, line.listItem == nil,
                let last = sections.indices.last, !sections[last].items.isEmpty
            {
                sections[last].items[sections[last].items.count - 1] += " " + line
            } else {
                if sections.isEmpty {
                    sections.append(Section(title: nil, items: []))
                }
                sections[sections.count - 1].items.append(line.listItem ?? line)
            }
        }

        self.init(title: title, sections: sections)
    }
}

extension Substring {
    fileprivate func trimmingWhitespace() -> String {
        String(drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    }
}

extension String {
    /// The level and the text of a heading, such as `## Fixes`, if it has text.
    fileprivate var heading: (level: Int, text: String)? {
        guard let (level, rest) = headingMarks else { return nil }
        let text = rest.trimmingWhitespace()
        return text.isEmpty ? nil : (level, text)
    }

    /// The text of a list item, such as `- Fixes`, `• Fixes` or `1. Fixes`, if
    /// it has text.
    fileprivate var listItem: String? {
        guard let rest = afterListMarker else { return nil }
        let text = rest.trimmingWhitespace()
        return text.isEmpty ? nil : text
    }

    /// Whether the line, with no white space at its ends, is a heading's
    /// marks or a list marker with no text, such as `##` or `-`.
    fileprivate var isBareMarker: Bool {
        headingMarks?.rest.isEmpty == true || afterListMarker?.isEmpty == true
    }

    /// The level of a heading's marks, and what follows them: nothing, or
    /// a space or a tab and the rest of the line.
    private var headingMarks: (level: Int, rest: Substring)? {
        let level = prefix(while: { $0 == "#" }).count
        let rest = dropFirst(level)
        guard (1...6).contains(level), rest.isEmpty || rest.first == " " || rest.first == "\t"
        else { return nil }
        return (level, rest)
    }

    /// What follows a list marker: nothing, or a space or a tab and the rest
    /// of the line.
    private var afterListMarker: Substring? {
        var rest = Substring(self)
        if let first = rest.first, "-*+•".contains(first) {
            rest = rest.dropFirst()
        } else {
            let digits = rest.prefix(while: \.isASCII).prefix(while: \.isNumber)
            guard !digits.isEmpty, rest.dropFirst(digits.count).first == "." else { return nil }
            rest = rest.dropFirst(digits.count + 1)
        }
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        return rest
    }
}
