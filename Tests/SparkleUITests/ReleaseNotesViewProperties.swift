import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// The items of release notes as the details show them.
@Suite(.hegel)
@MainActor
struct ReleaseNotesViewProperties {
    /// An item with no Markdown in it shows as its text, white space and all.
    @Test
    func plainItemsShowAsTheirText() throws {
        try property(reaching: ["run of spaces"]) { tc in
            let item = try tc.draw(.spacedText, named: "item")
            if item.contains("  ") { try tc.event("run of spaces") }
            #expect(String(ReleaseNotesView.inlineMarkdown(item).characters) == item)
        }
    }

    /// An item in backticks shows as its text, without the backticks, also
    /// with characters that are Markdown outside a code span.
    @Test
    func codeShowsAsItsText() throws {
        try property(reaching: ["Markdown in code"]) { tc in
            let code = try tc.draw(.codeText, named: "code")
            if code.contains(where: { "*_[]<>&\\".contains($0) }) {
                try tc.event("Markdown in code")
            }
            #expect(String(ReleaseNotesView.inlineMarkdown("`\(code)`").characters) == code)
        }
    }

    /// A link in the notes, or the page of a release, opens only when it is
    /// a web page or an email address: its scheme is http, https or mailto,
    /// in any letter case.
    @Test
    func onlyWebAndMailLinksOpen() throws {
        try property(reaching: ["opens", "does not open"]) { tc in
            let scheme = try tc.draw(
                .oneOf(
                    .element(of: [
                        "http", "https", "mailto", "file", "javascript", "ftp", "x-other-app",
                        "data", "ssh", "httpx", "mail", "web+http",
                    ]),
                    .string(of: .characters("abcdefghijklmnopqrstuvwxyz"), count: 1...8)
                ),
                named: "scheme"
            )
            let spelling = try tc.draw(
                .element(of: [scheme, scheme.uppercased(), scheme.capitalized]),
                named: "spelling"
            )
            let rest = try tc.draw(
                .element(of: [
                    "//example.com/notes", "support@example.com", "///Applications/Other.app",
                    "alert(1)", "",
                ]),
                named: "rest"
            )
            let url = try #require(URL(string: "\(spelling):\(rest)"))
            let opens = ["http", "https", "mailto"].contains(scheme)
            try tc.event(opens ? "opens" : "does not open")
            #expect(url.isWebOrMailLink == opens)
        }
    }
}
