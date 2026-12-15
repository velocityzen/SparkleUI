import HegelTesting

@testable import SparkleUI

/// A list in release notes, with lists in some of its items, written as HTML
/// and as Markdown. The HTML can have images, which the Markdown does not.
struct NotesList: Sendable {
    struct Item: Sendable {
        var text: String
        var items: [Item]
        var images = Images()
    }

    /// The HTML before an item's text, in place of its first space, and
    /// after it: images, or nothing.
    struct Images: Sendable {
        var before = ""
        var inside = " "
        var after = ""

        var any: Bool {
            before.contains("<img") || inside.contains("<img") || after.contains("<img")
        }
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
                let text = escaped(item.text).replacing(
                    " ",
                    with: item.images.inside,
                    maxReplacements: 1
                )
                return "<li>" + item.images.before + text + item.images.after
                    + (item.items.isEmpty ? "" : list(item.items, tag: "ul")) + "</li>"
            }
            return "<\(tag)>\(entries.joined())</\(tag)>"
        }
        return list(items, tag: isNumbered ? "ol" : "ul")
    }

    var allItems: [Item] {
        func all(_ items: [Item]) -> [Item] { items.flatMap { [$0] + all($0.items) } }
        return all(items)
    }

    var hasImages: Bool { allItems.contains { $0.images.any } }

    /// Whether an image stands in the place of a space in an item's text.
    var hasImageInText: Bool {
        allItems.contains { $0.text.contains(" ") && $0.images.inside.contains("<img") }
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
        return Hegel.zip(.plainText, items, .images).map {
            NotesList.Item(text: $0, items: $1, images: $2)
        }
    }
}

extension Gen where Value == NotesList.Images {
    /// No images in most items, and in others images with or without white
    /// space next to them.
    static var images: Gen<NotesList.Images> {
        let image = Gen<String>.element(of: [
            "<img src=\"x.png\">", "<img alt=\"New\" src=\"https://example.com/new.png\">",
            "<img src=\"a.png\"><img src=\"b.png\">",
        ])
        let end = Gen<String>.oneOf(
            .just(""),
            image,
            image.map { $0 + " " },
            image.map { " " + $0 }
        )
        let inside = Gen<String>.oneOf(
            .just(" "),
            image,
            image.map { " \($0) " },
            image.map { " " + $0 },
            image.map { $0 + " " }
        )
        return .oneOf(
            .just(NotesList.Images()),
            Hegel.zip(end, inside, end).map { NotesList.Images(before: $0, inside: $1, after: $2) }
        )
    }
}
