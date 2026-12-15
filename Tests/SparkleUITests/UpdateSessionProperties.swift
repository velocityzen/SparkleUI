import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// What the steps of an update session show, as Sparkle reports the
/// session: the release, the bytes of its download and the progress of
/// preparing it.
@Suite(.hegel)
@MainActor
struct UpdateSessionProperties {
    /// A download shows the bytes that Sparkle reported since the download
    /// started, up to `UInt64.max`, and the length that Sparkle expects last,
    /// which is nil until Sparkle sends one.
    @Test
    func downloadCountsTheBytesThatSparkleReports() throws {
        try property(
            reaching: ["download started", "bytes received", "length expected"],
            reachingAfter: ["count overflowed": 1_000]
        ) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            // The bytes that Sparkle reported, with no limit.
            var total: UInt128 = 0
            var expected: UInt64?
            // Some cases start in a download, which a mix of every event
            // reaches only now and then.
            if try tc.draw(.bool(), named: "starts in a download") {
                run.apply(.downloadStarted)
            }
            // Sparkle's reports of a download, more often than in a mix of
            // every event.
            let reports = Gen<Run.Event>.oneOf(
                Run.lengths.map { .downloadReceived($0) },
                Run.lengths.map { .downloadExpected($0) }
            )
            for _ in 0..<steps {
                let next =
                    run.updates.state.isDownloading
                    ? .oneOf(run.next(events), reports) : run.next(events)
                let event = try tc.draw(next, named: "event")
                let wasDownloading = run.updates.state.isDownloading
                run.apply(event)
                guard case .downloading(_, let shownReceived, let shownExpected) = run.updates.state
                else { continue }

                switch event {
                    case .downloadReceived(let length) where wasDownloading:
                        try tc.event("bytes received")
                        total += UInt128(length)
                        if total > UInt128(UInt64.max) { try tc.event("count overflowed") }
                    case .downloadExpected(let length) where wasDownloading:
                        try tc.event("length expected")
                        expected = length
                    case .downloadStarted:
                        try tc.event("download started")
                        (total, expected) = (0, nil)
                    default:
                        // The user chose to install: the download starts.
                        if !wasDownloading { (total, expected) = (0, nil) }
                }
                #expect(shownReceived == UInt64(min(total, UInt128(UInt64.max))))
                #expect(shownExpected == expected)
            }
        }
    }

    /// Preparing shows the progress that Sparkle sends, held to 0...1. It
    /// shows no progress until Sparkle sends a number, and keeps the progress
    /// that it knows when Sparkle sends one that is not a number.
    @Test
    func preparingShowsSparklesProgress() throws {
        try property(reaching: ["progress shown", "progress held", "not a number"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            var progress: Double?
            // Some cases start in preparing, which a mix of every event
            // reaches only now and then.
            if try tc.draw(.bool(), named: "starts preparing") {
                run.apply(.preparingStarted)
            }
            // Any number, as a mistake in Sparkle could send.
            let anyProgress = Gen<Double>.oneOf(
                .just(.nan),
                .element(of: [-1, 2, -.infinity, .infinity, 1.000_000_1, -0.0]),
                .double()
            )
            .map { Run.Event.preparingProgress($0) }
            for _ in 0..<steps {
                let next =
                    run.updates.state.isPreparing
                    ? .oneOf(run.next(events), anyProgress) : run.next(events)
                let event = try tc.draw(next, named: "event")
                let wasPreparing = run.updates.state.isPreparing
                run.apply(event)
                guard case .preparing(_, let shown) = run.updates.state else { continue }

                switch event {
                    case .preparingProgress(let value) where wasPreparing:
                        if value.isNaN {
                            try tc.event("not a number")
                        } else if (0...1).contains(value) {
                            try tc.event("progress shown")
                            progress = value
                        } else {
                            try tc.event("progress held")
                            progress = value < 0 ? 0 : 1
                        }
                    case .preparingStarted:
                        progress = nil
                    default:
                        if !wasPreparing { progress = nil }
                }
                #expect(shown == progress)
            }
        }
    }

    /// Each step of an update session shows the release that Sparkle found,
    /// with the notes that arrived for it: notes in Markdown at once, and
    /// notes in HTML once the details show. A session that Sparkle goes on
    /// with from an earlier one shows a release with no version.
    @Test
    func stepsShowTheReleaseOfTheSession() throws {
        try property(
            reaching: ["release shown", "notes shown", "HTML notes shown", "earlier session"]
        ) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            var release: UpdateRelease?
            var htmlWaits = false
            for _ in 0..<steps {
                let event = try tc.draw(run.next(events), named: "event")
                let state = run.updates.state
                run.apply(event)

                switch event {
                    case .found(let found, let notes, _, _):
                        release = found
                        if notes == .markdown { release?.notes = Run.notes }
                        htmlWaits = notes == .html
                    case .installsOnQuit(let found):
                        release = found
                        htmlWaits = false
                    case .notes(let notes):
                        guard case .available = state else { break }
                        if notes == .markdown { release?.notes = Run.notes }
                        htmlWaits = notes == .html
                    default:
                        break
                }
                if case .available = run.updates.state {
                    if htmlWaits, run.detailsShown {
                        try tc.event("HTML notes shown")
                        release?.notes = Run.notes
                        htmlWaits = false
                    }
                } else {
                    htmlWaits = false
                }
                if run.updates.state == .idle { release = nil }

                guard let shown = run.updates.state.release else { continue }
                try tc.event(release == nil ? "earlier session" : "release shown")
                if shown.notes != nil { try tc.event("notes shown") }
                #expect(shown == release ?? UpdateRelease(version: ""))
            }
        }
    }

    /// Notes in Markdown are read as they arrive. Notes in HTML are read
    /// only for the details, which take WebKit to read them: each read of
    /// HTML comes in an event that leaves the details on screen, and no
    /// notes in HTML wait while the details show.
    @Test
    func htmlNotesAreReadOnlyForTheDetails() throws {
        try property(reaching: ["HTML read", "HTML waits", "Markdown read with no details"]) {
            tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: try tc.draw(.bool(), named: "user asks"), tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            for _ in 0..<steps {
                let before = run.reads.count
                run.apply(try tc.draw(run.next(events), named: "event"))
                let reads = run.reads[before...]

                if reads.contains(where: \.isHTML) {
                    try tc.event("HTML read")
                    #expect(run.detailsShown, "HTML read with no details")
                }
                if reads.contains(where: { !$0.isHTML }), !run.detailsShown {
                    try tc.event("Markdown read with no details")
                }
                let waiting = run.updates.unreadNotes
                #expect(waiting?.isHTML != false, "Markdown waits")
                if waiting != nil {
                    try tc.event("HTML waits")
                    #expect(!run.detailsShown, "HTML waits while the details show")
                }
            }
        }
    }
}
