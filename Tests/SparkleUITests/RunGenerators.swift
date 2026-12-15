import Foundation
import HegelTesting

@testable import SparkleUI

extension Run {
    /// The calls that Sparkle makes after `state` when the update goes on.
    /// With `userAsks` false, none that comes from a check that the user
    /// started. Failures and the end of a session come from the other events.
    static func sparkleNext(_ state: UpdateState, userAsks: Bool) -> [Gen<Event>] {
        let found = Hegel.zip(releases, foundNotes, .bool()).map { release, notes, isDownloaded in
            Event.found(release, notes: notes, isDownloaded: isDownloaded, userInitiated: false)
        }
        switch state {
            case .idle:
                return [.just(.permission), releases.map { .installsOnQuit($0) }, found]
                    + (userAsks ? [.just(.startChecking)] : [])
            case .checking:
                let foundByUser = Hegel.zip(releases, foundNotes, .bool()).map {
                    release,
                    notes,
                    isDownloaded in
                    Event.found(
                        release,
                        notes: notes,
                        isDownloaded: isDownloaded,
                        userInitiated: userAsks
                    )
                }
                return [.just(.notFound), .just(.failed), foundByUser]
            case .available:
                // Sparkle waits for the user, and sends notes from a link.
                return [Gen<Notes>.element(of: Notes.allCases).map { .notes($0) }]
            case .downloading:
                return [
                    .just(.downloadStarted), lengths.map { .downloadExpected($0) },
                    lengths.map { .downloadReceived($0) }, .just(.preparingStarted),
                ]
            case .preparing:
                return [
                    Gen<Double>.double(in: 0...1).map { .preparingProgress($0) },
                    .just(.readyToInstall),
                ]
            case .readyToRestart:
                return [
                    .just(.installing(terminated: true)), .just(.installing(terminated: false)),
                    .just(.dismissed),
                ]
            case .installing:
                return [.just(.installed), .just(.dismissed)]
            case .permission, .upToDate, .failed:
                return [.just(.dismissed)]
        }
    }

    static let releases: Gen<UpdateRelease> = Hegel.zip(
        .element(of: ["1.3.0", "2.0", ""]),
        .bool(probability: 0.35),
        .optional(
            .element(of: [
                "https://example.com/release", "HTTP://example.com/release",
                "mailto:support@example.com", "file:///Applications/Other.app",
                "x-other-app://open", "javascript:alert(1)",
            ])
        )
    )
    .map { version, isInformationOnly, url in
        UpdateRelease(
            version: version,
            isInformationOnly: isInformationOnly,
            infoURL: url.flatMap(URL.init)
        )
    }

    static let lengths: Gen<UInt64> = .oneOf(
        .element(of: [0, 1, .max, .max - 1]),
        .integer(in: 0...10_000_000)
    )

    /// The notes that `Updates` reads, from any text.
    static let notes = ReleaseNotes(markdown: "- Fixes")

    /// The notes in the appcast item of a release that Sparkle finds.
    static let foundNotes: Gen<Notes?> = .optional(.element(of: Notes.allCases))

    /// A generator for each kind of event. With `userAsks` false, none that
    /// the user makes to see an update.
    static func kinds(userAsks: Bool) -> [Gen<Event>] {
        let simple: [Event] = [
            .permission, .notes(.markdown), .notes(.html), .notFound, .failed, .downloadStarted,
            .preparingStarted,
            .readyToInstall, .installing(terminated: true), .installing(terminated: false),
            .installed, .dismissed, .pillAppears, .pillDisappears, .closeDetails,
        ]

        var kinds: [Gen<Event>] = simple.map { .just($0) }
        kinds += [
            Hegel.zip(releases, foundNotes, .bool()).map {
                .found($0, notes: $1, isDownloaded: $2, userInitiated: false)
            },
            releases.map { .installsOnQuit($0) },
            lengths.map { .downloadExpected($0) },
            lengths.map { .downloadReceived($0) },
            Gen<Double>.oneOf(.element(of: [.nan, -1, 2]), .double(in: 0...1)).map {
                .preparingProgress($0)
            },
            Gen<UpdateAction>.element(of: UpdateAction.allCases).map { .perform($0) },
        ]
        if userAsks {
            kinds += [Event.startChecking, .focus, .checkForUpdates, .showDetails].map { .just($0) }
            kinds.append(
                Hegel.zip(releases, foundNotes, .bool()).map {
                    .found($0, notes: $1, isDownloaded: $2, userInitiated: true)
                }
            )
        }
        return kinds
    }
}
