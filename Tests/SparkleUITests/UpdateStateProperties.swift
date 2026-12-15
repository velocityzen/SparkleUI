import AppKit
import HegelTesting
import Testing

@testable import SparkleUI

@Suite(.hegel)
@MainActor
struct UpdateStateProperties {
    /// The summary of a step is one line: empty only while no update goes
    /// on, with the version when it is known, and with the percent done,
    /// rounded down, when the progress is known. The progress is a `Double`,
    /// which is a little off for a share such as 0.29, or for 2^64 − 2 of
    /// 2^64 − 1 bytes: the percent can be a billionth off the progress, as
    /// `UpdateState.percent` documents.
    @Test
    func summaryNamesTheStep() throws {
        try property(
            examples: [
                // 99% of the bytes, with a progress that rounds to 1.
                [
                    "state": UpdateState.downloading(
                        UpdateRelease(version: "1.3.0"),
                        received: .max - 1,
                        expected: .max
                    )
                ]
            ],
            reaching: ["percent", "version", "no version"]
        ) { tc in
            let state = try tc.draw(Run.states, named: "state")
            let summary = state.summary

            #expect(summary.isEmpty == (state == .idle))
            let hasLineBreak = summary.contains(where: \.isNewline)
            #expect(!hasLineBreak)
            if let progress = state.progress {
                try tc.event("percent")
                let percent = try #require(Self.percent(in: summary), "\(summary)")
                #expect((0...100).contains(percent))
                #expect(Double(percent) <= progress * 100 + 1e-9, "\(percent)% for \(progress)")
                #expect(progress * 100 < Double(percent + 1) + 1e-9, "\(percent)% for \(progress)")
            } else {
                #expect(Self.percent(in: summary) == nil)
            }
            switch state {
                case .available(let release, _), .readyToRestart(let release):
                    if release.version.isEmpty {
                        try tc.event("no version")
                        #expect(summary.last?.isLetter == true, "\(summary)")
                    } else {
                        try tc.event("version")
                        #expect(summary.hasSuffix(release.version))
                    }
                default:
                    break
            }
        }
    }

    /// A download's progress is the share of the expected bytes received:
    /// none until the length is known, 0 before any byte, 1 once every byte
    /// arrived, and never less after more bytes arrive.
    @Test
    func downloadProgressIsTheShareReceived() throws {
        try property(reaching: ["unknown length", "nothing yet", "partly done", "done"]) { tc in
            let expected = try tc.draw(.optional(Run.lengths), named: "expected")
            let received = try tc.draw(
                .oneOf(
                    .just(0),
                    Run.lengths,
                    .element(of: expected.map { [$0 &- 1, $0, $0 &+ 1] } ?? [0]),
                    .integer(in: 0...(expected ?? 0))
                ),
                named: "received"
            )
            let more = try tc.draw(Run.lengths, named: "more")
            let release = UpdateRelease(version: "1.3.0")
            func progress(_ received: UInt64) -> Double? {
                UpdateState.downloading(release, received: received, expected: expected).progress
            }

            guard let expected, expected > 0 else {
                try tc.event("unknown length")
                #expect(progress(received) == nil)
                return
            }
            let share = try #require(progress(received))
            #expect((0...1).contains(share))
            if received == 0 {
                try tc.event("nothing yet")
                #expect(share == 0)
            } else if received >= expected {
                try tc.event("done")
                #expect(share == 1)
            } else {
                try tc.event("partly done")
                #expect(share == Double(received) / Double(expected))
            }
            let (sum, overflow) = received.addingReportingOverflow(more)
            let later = try #require(progress(overflow ? .max : sum))
            #expect(later >= share)
        }
    }

    /// The percent at the end of a summary, such as 29 in "Downloading
    /// Update… 29%", as the locale of the tests writes a percent.
    static func percent(in summary: String) -> Int? {
        (0...100).first { summary.hasSuffix(" " + $0.formatted(.percent)) }
    }

    /// The percent in the summary is the share done, in whole percent and
    /// rounded down: 29 of 100 bytes is 29%, and preparing at 0.29 is 29%.
    @Test
    func percentIsTheShareDone() throws {
        try property(reaching: ["download", "preparing", "done"]) { tc in
            let release = UpdateRelease(version: "1.3.0")
            if try tc.draw(.bool(), named: "download") {
                try tc.event("download")
                let expected = try tc.draw(
                    .oneOf(.element(of: [100, 1_000, 3, 7]), Run.lengths.filter { $0 > 0 }),
                    named: "expected"
                )
                let received = try tc.draw(
                    .oneOf(.integer(in: 0...expected), Run.lengths),
                    named: "received"
                )
                let state = UpdateState.downloading(release, received: received, expected: expected)
                let share = UInt128(min(received, expected)) * 100 / UInt128(expected)
                if share == 100 { try tc.event("done") }
                #expect(Self.percent(in: state.summary) == Int(share))
            } else {
                try tc.event("preparing")
                let hundredths = try tc.draw(.int(in: 0...100), named: "hundredths")
                let state = UpdateState.preparing(release, progress: Double(hundredths) / 100)
                if hundredths == 100 { try tc.event("done") }
                #expect(Self.percent(in: state.summary) == hundredths)
            }
        }
    }

    /// Preparing has a progress from 0 to 1, or none, whatever number the
    /// step holds: the number held to 0...1, or none for a number that is
    /// not a number. Its summary shows it. A step that `Updates.preview`
    /// takes from an app can hold any number.
    @Test
    func preparingProgressStaysInItsRange() throws {
        try property(reaching: ["not a number", "out of range"]) { tc in
            let number = try tc.draw(
                .oneOf(.element(of: [.nan, .infinity, -.infinity, 1e20, -1e20, -0.0]), .double()),
                named: "progress"
            )
            let state = UpdateState.preparing(UpdateRelease(version: "1.3.0"), progress: number)

            if number.isNaN {
                try tc.event("not a number")
                #expect(state.progress == nil)
                #expect(Self.percent(in: state.summary) == nil)
            } else {
                if !(0...1).contains(number) { try tc.event("out of range") }
                let progress = try #require(state.progress)
                #expect(progress == ((0...1).contains(number) ? number : (number < 0 ? 0 : 1)))
                #expect(Self.percent(in: state.summary).map { (0...100).contains($0) } == true)
            }
        }
    }

    /// Every step has a symbol that the system has.
    @Test
    func everyStepHasASymbol() throws {
        try property { tc in
            let state = try tc.draw(Run.states, named: "state")
            #expect(
                NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil) != nil,
                "no symbol \(state.symbol)"
            )
        }
    }
}

extension UpdateState {
    var isDownloading: Bool {
        if case .downloading = self { true } else { false }
    }

    var isPreparing: Bool {
        if case .preparing = self { true } else { false }
    }

    var isReadyToRestart: Bool {
        if case .readyToRestart = self { true } else { false }
    }
}

/// The message of a failed update.
@Suite(.hegel)
@MainActor
struct ErrorMessageProperties {
    /// The message of an error is its description, then its suggestion when
    /// it has one that says more, with no white space at its ends.
    @Test
    func messageIsTheDescriptionAndTheSuggestion() throws {
        try property(reaching: ["suggestion", "no suggestion", "same suggestion"]) { tc in
            let text = Gen<String>.oneOf(
                .element(of: ["", " ", "The feed could not be loaded.", "Try again later. "]),
                .string(count: 0...20)
            )
            let description = try tc.draw(text, named: "description")
            let suggestion = try tc.draw(
                .optional(.oneOf(.just(description), text)),
                named: "suggestion"
            )
            var userInfo: [String: Any] = [NSLocalizedDescriptionKey: description]
            userInfo[NSLocalizedRecoverySuggestionErrorKey] = suggestion
            let error = NSError(domain: "SparkleUITests", code: 1, userInfo: userInfo)
            let message = UpdateDriver.message(error)

            let tidy = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
            let said = tidy(error.localizedDescription)
            let more = suggestion.map(tidy) ?? ""
            #expect(
                message == tidy(message),
                "\(message.debugDescription) has white space at its ends"
            )
            if more.isEmpty || more == said {
                try tc.event(more.isEmpty ? "no suggestion" : "same suggestion")
                #expect(message == said)
            } else {
                try tc.event("suggestion")
                #expect(message == [said, more].filter { !$0.isEmpty }.joined(separator: " "))
            }
        }
    }
}

extension Run {
    /// Any step, with any values: byte counts, and progress that can be any
    /// number, as a step from `Updates.preview` can hold.
    static let states: Gen<UpdateState> = .oneOf(
        .element(of: [.idle, .permission, .checking]),
        Hegel.zip(releases, .bool()).map { .available($0, isDownloaded: $1) },
        Hegel.zip(releases, lengths, .optional(lengths)).map {
            .downloading($0, received: $1, expected: $2)
        },
        Hegel.zip(
            releases,
            .optional(
                .oneOf(
                    .element(of: [0, 1, 0.5, 0.99, 0.999, .nan, -1, 2, .infinity, -.infinity]),
                    .double(in: 0...1),
                    .double()
                )
            )
        )
        .map { .preparing($0, progress: $1) },
        releases.map { .readyToRestart($0) },
        releases.map { .installing($0) },
        Gen<String>.string(count: 0...20).map { .upToDate(message: $0) },
        Gen<String>.string(count: 0...20).map { .failed(message: $0) }
    )
}
