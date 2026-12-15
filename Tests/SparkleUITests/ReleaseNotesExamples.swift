import Testing

@testable import SparkleUI

@Suite
struct ReleaseNotesExamples {
    /// Notes with a title, sections with emoji, long items and inline code,
    /// read as their sections and items.
    @Test
    func titleAndSections() {
        let notes = ReleaseNotes(
            markdown: """
                # What is new in My App since 1.1.0

                ## ✨ New features

                - The app updates itself: it checks on its own, and Check for Updates… in the menu checks now
                - A new app icon

                ## 🐛 Fixes

                - Finder and the update notice show the version 1.2.1. Version 1.2.0 showed 1.1.0

                ## Changes to know about

                - A link with a value that the app does not know, such as `myapp://open/of`, does nothing

                """
        )

        #expect(notes.title == "What is new in My App since 1.1.0")
        #expect(
            notes.sections.map(\.title) == ["✨ New features", "🐛 Fixes", "Changes to know about"]
        )
        #expect(notes.sections.map(\.items.count) == [2, 1, 1])
        #expect(notes.sections[2].items[0].contains("`myapp://open/of`"))
    }

    /// A nested list gives one flat list.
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

    /// An image in HTML notes is not text: an image alone gives no item, and
    /// an image between two words leaves one space between them.
    @Test(arguments: [
        ("<ul><li>One</li></ul><img src=\"x.png\">", ["One"]),
        ("<p>Fixes <img src=\"x.png\"> the crash</p>", ["Fixes the crash"]),
        ("<p>Fixes<img src=\"x.png\">the crash</p>", ["Fixes the crash"]),
        ("<p><img src=\"x.png\"></p><p>Fixes</p>", ["Fixes"]),
        ("<p>New <img src=\"a.png\"> <img src=\"b.png\"> icons</p>", ["New icons"]),
    ])
    @MainActor
    func htmlImagesAreNotText(html: String, items: [String]) {
        #expect(
            ReleaseNotes(html, format: "html")
                == ReleaseNotes(title: nil, sections: [.init(title: nil, items: items)])
        )
    }
}
