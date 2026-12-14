import AppKit
import HegelTesting
import Testing

@testable import SparkleUI

/// The shine of the menu bar icon, drawn over icons of any shape.
@Suite(.hegel)
@MainActor
struct MenuBarShineProperties {
    /// The shine colors the icon only where the icon is: each pixel keeps
    /// the icon's alpha.
    @Test
    func shineKeepsTheIconsShape() throws {
        try property { tc in
            let icon = try drawIcon(tc)
            let sweep = try tc.draw(.optional(.sweep), named: "sweep")
            let isDark = try tc.draw(.bool(), named: "dark menu bar")
            let original = try Pixels(icon)
            let image = MenuBarShine.image(icon, sweep: sweep, isDark: isDark)
            let shine = try Pixels(image)

            #expect(image.size == icon.size)
            let changed = (0..<original.count).filter {
                abs(Int(shine.alpha($0)) - Int(original.alpha($0))) > 2
            }
            #expect(changed.isEmpty, "the alpha of pixels \(changed) changed")
        }
    }

    /// The shine is not a template image: the menu bar would draw a
    /// template in one color, and the gold would not show.
    @Test
    func shineIsNotATemplate() throws {
        try property { tc in
            let icon = try drawIcon(tc)
            icon.isTemplate = try tc.draw(.bool(), named: "template icon")
            let sweep = try tc.draw(.optional(.sweep), named: "sweep")
            let isDark = try tc.draw(.optional(.bool()), named: "dark menu bar")
            #expect(!MenuBarShine.image(icon, sweep: sweep, isDark: isDark).isTemplate)
        }
    }

    /// The band of light is beyond the left edge at the start of a sweep,
    /// and beyond the right edge at its end: the icon shows no band then.
    @Test
    func bandIsOffTheIconAtTheEndsOfASweep() throws {
        try property(
            examples: [
                // The band was across the icon at 0 and at 1.
                [
                    "width": 1, "height": 1, "alphas": [UInt8(255)], "dark menu bar": false,
                    "sweep": 0.0,
                ],
                [
                    "width": 16, "height": 16, "alphas": [UInt8](repeating: 255, count: 256),
                    "dark menu bar": true, "sweep": 1.0,
                ],
            ]
        ) { tc in
            let icon = try drawIcon(tc)
            let isDark = try tc.draw(.bool(), named: "dark menu bar")
            let end = try tc.draw(.element(of: [0.0, 1.0]), named: "sweep")
            let plain = try Pixels(MenuBarShine.image(icon, sweep: nil, isDark: isDark))
            let swept = try Pixels(MenuBarShine.image(icon, sweep: end, isDark: isDark))

            let lit = (0..<plain.count).filter { swept.brightness($0) > plain.brightness($0) + 6 }
            #expect(lit.isEmpty, "the band lights pixels \(lit) at sweep \(end)")
        }
    }

    /// The gold is deeper on a light menu bar than on a dark one, at each
    /// pixel where the icon is opaque.
    @Test
    func goldIsDeeperOnALightMenuBar() throws {
        try property(reaching: ["opaque pixels"]) { tc in
            let icon = try drawIcon(tc)
            let sweep = try tc.draw(.optional(.sweep), named: "sweep")
            let original = try Pixels(icon)
            let light = try Pixels(MenuBarShine.image(icon, sweep: sweep, isDark: false))
            let dark = try Pixels(MenuBarShine.image(icon, sweep: sweep, isDark: true))

            let opaque = (0..<original.count).filter { original.alpha($0) == 255 }
            if !opaque.isEmpty { try tc.event("opaque pixels") }
            let pale = opaque.filter { light.brightness($0) >= dark.brightness($0) }
            #expect(pale.isEmpty, "the gold on a light menu bar is not deeper at pixels \(pale)")
        }
    }

    /// The band moves to the right as the sweep goes on: on each row of an
    /// opaque icon, the center of the light at a later sweep is not to the
    /// left of its center at an earlier sweep.
    @Test
    func bandMovesRight() throws {
        try property(reaching: ["row compared"]) { tc in
            let (width, height) = try drawSize(tc)
            let icon = try makeIcon(
                width: width,
                height: height,
                alphas: .init(repeating: 255, count: width * height)
            )
            let isDark = try tc.draw(.bool(), named: "dark menu bar")
            let first = try tc.draw(.oneOf(.sweep, .double(in: 0.25...0.75)), named: "first sweep")
            let second = try tc.draw(
                .oneOf(.sweep, .double(in: 0.25...0.75)),
                named: "second sweep"
            )
            let plain = try Pixels(MenuBarShine.image(icon, sweep: nil, isDark: isDark))
            let early = try Pixels(
                MenuBarShine.image(icon, sweep: min(first, second), isDark: isDark)
            )
            let late = try Pixels(
                MenuBarShine.image(icon, sweep: max(first, second), isDark: isDark)
            )

            for row in 0..<height {
                guard let earlyCenter = early.centerOfLight(over: plain, row: row),
                    let lateCenter = late.centerOfLight(over: plain, row: row)
                else { continue }
                try tc.event("row compared")
                #expect(
                    lateCenter >= earlyCenter - 0.5,
                    "row \(row): \(earlyCenter) then \(lateCenter)"
                )
            }
        }
    }

    /// The band leans to the right: on an opaque icon, the center of the
    /// light on a row is not to the left of its center on the row below.
    @Test
    func bandLeansRight() throws {
        try property(reaching: ["rows compared"]) { tc in
            let (width, height) = try drawSize(tc)
            let icon = try makeIcon(
                width: width,
                height: height,
                alphas: .init(repeating: 255, count: width * height)
            )
            let isDark = try tc.draw(.bool(), named: "dark menu bar")
            let sweep = try tc.draw(.oneOf(.sweep, .double(in: 0.25...0.75)), named: "sweep")
            let plain = try Pixels(MenuBarShine.image(icon, sweep: nil, isDark: isDark))
            let swept = try Pixels(MenuBarShine.image(icon, sweep: sweep, isDark: isDark))

            // Row 0 is the top row.
            let centers = (0..<height).map { swept.centerOfLight(over: plain, row: $0) }
            for row in 1..<max(height, 1) {
                guard let above = centers[row - 1], let below = centers[row] else { continue }
                try tc.event("rows compared")
                #expect(above >= below - 0.5, "row \(row - 1) at \(above), row \(row) at \(below)")
            }
        }
    }

    private func drawSize(_ tc: TestCase) throws -> (width: Int, height: Int) {
        let side = Gen<Int>.oneOf(.element(of: [2, 16, 18, 22, 44]), .int(in: 2...48))
        return (try tc.draw(side, named: "width"), try tc.draw(side, named: "height"))
    }

    /// A template image for the menu bar: black, with any alpha in each
    /// pixel.
    private func drawIcon(_ tc: TestCase) throws -> NSImage {
        let side = Gen<Int>.oneOf(.element(of: [1, 2, 16, 18, 22]), .int(in: 1...32))
        let width = try tc.draw(side, named: "width")
        let height = try tc.draw(side, named: "height")
        let alpha = Gen<UInt8>.oneOf(.element(of: [0, 255]), .integer(in: 0...255))
        let count = width * height
        let alphas = try tc.draw(.array(of: alpha, count: count...count), named: "alphas")
        return try makeIcon(width: width, height: height, alphas: alphas)
    }

    /// A black icon with `alphas`, row by row from the top.
    private func makeIcon(width: Int, height: Int, alphas: [UInt8]) throws -> NSImage {
        let count = width * height
        var bytes = [UInt8](repeating: 0, count: count * 4)
        for (pixel, alpha) in alphas.enumerated() {
            bytes[pixel * 4 + 3] = alpha
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(
            CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: Pixels.space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        )
        let icon = NSImage(cgImage: image, size: NSSize(width: width, height: height))
        icon.isTemplate = true
        return icon
    }
}

/// The details window, which takes the size of the details.
@Suite(.hegel)
@MainActor
struct DetailsWindowProperties {
    /// The window's content takes the size that it is given, rounded up to
    /// whole points, with the window's top-left corner in place. A size
    /// within a point of the content's size, under a point wide or high, or
    /// not finite, changes nothing.
    @Test
    func windowFitsItsContent() throws {
        try property(
            examples: [
                // A height just over one point fits in two.
                [
                    "style": NSWindow.StyleMask([.titled, .closable]),
                    "width": 1.0, "height": 1.0, "x": 0.0, "y": 0.0, "odd size": false,
                    "fit width": 2.0, "fit height": 1.000_000_000_000_000_2,
                ]
            ],
            reaching: ["resized", "within a point", "not a size"]
        ) { tc in
            let window = try drawWindow(tc)
            let frame = window.frame
            let content = window.contentRect(forFrameRect: frame)
            let size = try drawFit(near: content.size, tc)

            window.fitContent(to: size)
            let fitted = window.contentRect(forFrameRect: window.frame)

            let isSize =
                size.width >= 1 && size.height >= 1 && size.width.isFinite && size.height.isFinite
            if !isSize {
                try tc.event("not a size")
                #expect(window.frame == frame)
            } else if abs(size.width - content.width) < 1, abs(size.height - content.height) < 1 {
                try tc.event("within a point")
                #expect(window.frame == frame)
            } else {
                try tc.event("resized")
                let sides = [(fitted.width, size.width), (fitted.height, size.height)]
                for (fittedSide, sizeSide) in sides {
                    #expect(fittedSide == fittedSide.rounded(), "\(fittedSide) is not whole")
                    // A difference, not `sizeSide + 1`: that sum rounds to
                    // a whole number when `sizeSide` is just over one.
                    #expect(sizeSide <= fittedSide && fittedSide - sizeSide < 1)
                }
                #expect(window.frame.maxY == frame.maxY, "the top edge moved")
                #expect(window.frame.minX == frame.minX, "the left edge moved")
            }
        }
    }

    /// A window that is not on screen, with a style, a content size and an
    /// origin. The details window is titled and closable.
    private func drawWindow(_ tc: TestCase) throws -> NSWindow {
        let side = Gen<Double>.oneOf(.element(of: [1, 100, 480]), .double(in: 1...2000))
        let start = CGSize(
            width: try tc.draw(side, named: "width"),
            height: try tc.draw(side, named: "height")
        )
        let origin = CGPoint(
            // Screens to the left of or below the main screen have negative
            // coordinates.
            x: try tc.draw(.double(in: -3000...3000), named: "x"),
            y: try tc.draw(.double(in: -3000...3000), named: "y")
        )
        let window = NSWindow(
            contentRect: CGRect(origin: origin, size: start),
            styleMask: try tc.draw(
                .element(of: [
                    [.titled, .closable], [.titled, .closable, .resizable, .miniaturizable],
                    [.titled, .closable, .fullSizeContentView], [.borderless],
                ]),
                named: "style"
            ),
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        return window
    }

    /// A size to fit to: mostly near `content`, and in some cases under a
    /// point or not finite.
    private func drawFit(near content: CGSize, _ tc: TestCase) throws -> CGSize {
        let isOdd = try tc.draw(.bool(probability: 0.2), named: "odd size")
        func near(_ side: Double) -> Gen<Double> {
            isOdd
                ? .oneOf(
                    .element(of: [0, 0.5, 0.999, 1, -1, .infinity, -.infinity, .nan]),
                    .double(in: 0...3000)
                )
                : .oneOf(
                    .element(of: [side, side - 1, side + 1, side - 0.5, side + 0.5, side + 1.5]),
                    .element(of: [1, 1.5]),
                    .double(in: 1...3000)
                )
        }
        return CGSize(
            width: try tc.draw(near(content.width), named: "fit width"),
            height: try tc.draw(near(content.height), named: "fit height")
        )
    }
}

/// The pixels of an image drawn at its size in sRGB: red, green, blue and
/// alpha, each from 0 to 255, with the colors premultiplied by alpha.
struct Pixels {
    static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    let count: Int
    let width: Int
    private let bytes: [UInt8]

    @MainActor
    init(_ image: NSImage) throws {
        let width = Int(image.size.width)
        let height = Int(image.size.height)
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: Self.space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(
            in: CGRect(x: 0, y: 0, width: width, height: height),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()

        let data = try #require(context.data)
        count = width * height
        self.width = width
        bytes = Array(
            UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: count * 4)
        )
    }

    func alpha(_ pixel: Int) -> UInt8 {
        bytes[pixel * 4 + 3]
    }

    /// Where the light that this image adds over `plain` is centered on
    /// `row`, from 0 at the left edge, or nil when it adds almost none.
    func centerOfLight(over plain: Pixels, row: Int) -> Double? {
        let light = (0..<width).map {
            max(0, brightness(row * width + $0) - plain.brightness(row * width + $0))
        }
        let total = light.reduce(0, +)
        guard total >= 30 else { return nil }
        return Double(zip(0..., light).map { $0 * $1 }.reduce(0, +)) / Double(total) + 0.5
    }

    /// The sum of the red, green and blue of a pixel.
    func brightness(_ pixel: Int) -> Int {
        Int(bytes[pixel * 4]) + Int(bytes[pixel * 4 + 1]) + Int(bytes[pixel * 4 + 2])
    }
}

extension Gen where Value == Double {
    /// Where the band of light is in a sweep, from 0 to 1.
    static var sweep: Gen<Double> {
        .oneOf(.element(of: [0, 0.5, 1]), .double(in: 0...1))
    }
}
