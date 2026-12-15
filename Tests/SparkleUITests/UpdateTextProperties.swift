import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// The words of the details for each step. The tests read them in English,
/// the package's only language.
@Suite(.hegel)
@MainActor
struct UpdateTextProperties {
    /// How often Sparkle checks reads in the largest of weeks, days, hours
    /// and minutes that measures the interval with nothing left over, with
    /// no number for one: "every day", "every 2 weeks". A number reads as
    /// the locale writes it. The interval rounds to whole minutes, from 1
    /// minute to 2^31 − 1 minutes, and an interval that is not a number
    /// reads as a day.
    @Test
    func checkFrequencyNamesTheInterval() throws {
        try property(
            reaching: ["weeks", "days", "hours", "minutes", "one", "rounded", "not a number"]
        ) { tc in
            let unit = try tc.draw(.element(of: [60.0, 3600, 86_400, 604_800]), named: "unit")
            let interval = try tc.draw(
                .oneOf(
                    Gen<Int>.int(in: 1...30).map { Double($0) * unit },
                    Hegel.zip(.int(in: 1...30), .double(in: -29...29)).map {
                        Double($0) * unit + $1
                    },
                    .element(of: [0, -1, 29.9, 30, 90, .infinity, -.infinity]),
                    .just(.nan),
                    .double()
                ),
                named: "interval"
            )
            let phrase = Updates.checkFrequency(interval)

            let match = try #require(
                phrase.wholeMatch(of: /every (?:(\S+) )?(minute|hour|day|week)(s?)/),
                "\(phrase)"
            )
            let count = try match.1.map { try #require(Int($0.filter(\.isNumber))) } ?? 1
            #expect(match.1.map { $0 == count.formatted() } ?? true, "\(phrase)")
            let size = try #require(
                ["minute": 1, "hour": 60, "day": 1440, "week": 10_080][match.2]
            )
            try tc.event("\(match.2)s")
            if count == 1 { try tc.event("one") }
            if interval.isNaN { try tc.event("not a number") }
            if !interval.isNaN, interval != (interval / 60).rounded() * 60 {
                try tc.event("rounded")
            }
            // One is a word, and more is a number and a plural.
            #expect((match.1 == nil) == (count == 1), "\(phrase)")
            #expect(match.3.isEmpty == (count == 1), "\(phrase)")

            let minutes =
                interval.isNaN ? 1440 : Int(min(max((interval / 60).rounded(), 1), 2_147_483_647))
            #expect(count * size == minutes, "\(phrase) for \(interval) seconds")
            for larger in [60, 1440, 10_080] where larger > size {
                #expect(!minutes.isMultiple(of: larger), "\(phrase) for \(minutes) minutes")
            }
        }
    }

    /// Each title of the details starts with a capital letter, or with the
    /// app's name as it is written. A title with a release names the app
    /// and the version when the version is known, and has no gap where a
    /// version that is not known would be.
    @Test
    func titlesNameTheRelease() throws {
        try property(reaching: ["version", "no version", "name in lowercase"]) { tc in
            let appName = try tc.draw(
                .element(of: ["My App", "iTerm", "café", "App 2", "X"]),
                named: "app"
            )
            let updates = Updates(presentation: .window, appName: appName, currentVersion: "1.2.0")
            updates.state = try tc.draw(Run.states, named: "state")
            let title = updates.detailsTitle
            if appName.first?.isLowercase == true { try tc.event("name in lowercase") }

            #expect(title.hasPrefix(appName) || title.first?.isUppercase == true, "\(title)")
            #expect(!title.contains("  "), "\(title)")
            if let release = updates.state.release {
                if release.version.isEmpty {
                    try tc.event("no version")
                } else {
                    try tc.event("version")
                    #expect(title.contains("\(appName) \(release.version)"), "\(title)")
                }
            }
        }
    }

    /// The line under the title of an update that is available lists what
    /// is known, in this order: the version that runs, the release's date,
    /// and the size of its download, apart by " · ". With nothing known,
    /// there is no line.
    @Test
    func availableSubtitleListsWhatIsKnown() throws {
        try property(reaching: ["all known", "some known", "nothing known"]) { tc in
            let current = try tc.draw(
                .element(of: ["1.2.0", "", "2026.12 (4)"]),
                named: "current version"
            )
            let date = try tc.draw(
                .optional(
                    Gen<Double>.double(in: -1e10...1e10).map(Date.init(timeIntervalSince1970:))
                ),
                named: "date"
            )
            let size = try tc.draw(.optional(Run.lengths), named: "size")
            let updates = Updates(presentation: .window, appName: "My App", currentVersion: current)
            updates.state = .available(
                UpdateRelease(version: "1.3.0", date: date, size: size),
                isDownloaded: try tc.draw(.bool(), named: "downloaded")
            )

            let known = [
                current.isEmpty ? nil : current,
                date?.formatted(date: .abbreviated, time: .omitted),
                size.map(UpdateState.bytes),
            ]
            .compactMap { $0 }
            try tc.event(
                known.count == 3 ? "all known" : known.isEmpty ? "nothing known" : "some known"
            )
            guard let subtitle = updates.detailsSubtitle else {
                #expect(known.isEmpty, "no line for \(known)")
                return
            }
            let parts = subtitle.components(separatedBy: " · ")
            #expect(parts.count == known.count, "\(subtitle)")
            for (part, value) in zip(parts, known) {
                #expect(part.contains(value), "\(part) has no \(value)")
            }
        }
    }

    /// The line under the title of each other step: the question names the
    /// app and how often it checks, an update that is ready names the app,
    /// a message shows as it is, and the steps that go on have no line.
    @Test
    func subtitleOfEachStep() throws {
        try property(reaching: ["question", "ready", "message", "no line"]) { tc in
            let interval = try tc.draw(
                .oneOf(.element(of: [3600, 86_400, 604_800]), .double(in: 60...1e8)),
                named: "interval"
            )
            let updates = Updates(presentation: .window, appName: "My App", currentVersion: "1.2.0")
            updates.checkInterval = interval
            updates.state = try tc.draw(
                .oneOf(Run.states, .just(.permission), Run.releases.map { .readyToRestart($0) }),
                named: "state"
            )
            let subtitle = updates.detailsSubtitle

            switch updates.state {
                case .permission:
                    try tc.event("question")
                    #expect(subtitle?.contains("My App") == true)
                    #expect(subtitle?.contains(Updates.checkFrequency(interval)) == true)
                case .readyToRestart:
                    try tc.event("ready")
                    #expect(subtitle?.contains("My App") == true)
                case .upToDate(let message), .failed(let message):
                    try tc.event("message")
                    #expect(subtitle == message)
                case .idle, .checking, .downloading, .preparing, .installing:
                    try tc.event("no line")
                    #expect(subtitle == nil)
                case .available:
                    // `availableSubtitleListsWhatIsKnown`
                    break
            }
        }
    }

    /// The text of a download shows no more than the size: what arrived,
    /// held to the size, then the size. While the size is not known, or is
    /// 0, it shows only what arrived. A step that does not download has no
    /// text.
    @Test
    func downloadedTextShowsNoMoreThanTheSize() throws {
        try property(reaching: ["more than the size", "size not known", "not a download"]) { tc in
            let downloads = Hegel.zip(Run.releases, Run.lengths, .optional(Run.lengths)).map {
                UpdateState.downloading($0, received: $1, expected: $2)
            }
            let state = try tc.draw(.oneOf(Run.states, downloads, downloads), named: "state")
            let text = state.downloadedText
            guard case .downloading(_, let received, let expected) = state else {
                try tc.event("not a download")
                #expect(text == nil)
                return
            }
            if let expected, expected > 0 {
                if received > expected { try tc.event("more than the size") }
                let shown = UpdateState.bytes(min(received, expected))
                #expect(text?.hasPrefix(shown + " ") == true, "\(text ?? "nil")")
                #expect(text?.hasSuffix(" " + UpdateState.bytes(expected)) == true)
            } else {
                try tc.event("size not known")
                #expect(text == UpdateState.bytes(received))
            }
        }
    }
}
