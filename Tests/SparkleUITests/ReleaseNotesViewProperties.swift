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
}
