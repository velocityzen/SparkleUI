// swift-tools-version: 6.2

import PackageDescription

/// Sparkle updates without Sparkle's windows. An app shows an update in a
/// quiet way: a pill in its window, or a shine on its menu bar icon. A window
/// with the release notes opens only when the user asks for it.
///
/// The tools version is 6.2 so that Xcode 26.1 can build an app with it. Only
/// `swift test` needs Swift 6.3, for hegel-swift. Xcode does not fetch
/// hegel-swift for an app, because only the test target uses it.
let swiftSettings: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]

let package = Package(
    name: "SparkleUI",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SparkleUI", targets: ["SparkleUI"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
        .package(url: "https://github.com/velocityzen/hegel-swift.git", from: "0.53.0"),
    ],
    targets: [
        .target(
            name: "SparkleUI",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SparkleUITests",
            dependencies: [
                "SparkleUI",
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
