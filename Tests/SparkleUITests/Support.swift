import Foundation
import HegelTesting

@testable import SparkleUI

/// One test case: `Updates` with no Sparkle, and a record of the answers
/// that it gave.
@MainActor
final class Run {
    let updates: Updates
    let answers = Answers()
    private(set) var urls: [URL] = []
    private(set) var checks = 0
    /// The calls that open the details window, true, and close it, false.
    private(set) var windowCalls: [Bool] = []
    /// The events that Sparkle sends from inside its replies, one for each
    /// answer that `Updates` gives, as Sparkle can.
    var callbacks: [Event] = []

    init(presentation: Updates.Presentation) {
        updates = Updates(presentation: presentation, appName: "My App", currentVersion: "1.2.0")
        updates.openURL = { [unowned self] in urls.append($0) }
        updates.startCheck = { [unowned self] in checks += 1 }
        updates.presentWindow = { [unowned self] in windowCalls.append($0) }
    }

    /// A call from Sparkle, or an action of the user.
    enum Event: CustomStringConvertible {
        case permission
        case startChecking
        case found(UpdateRelease, isDownloaded: Bool, userInitiated: Bool)
        case notes
        case notFound
        case failed
        case downloadStarted
        case downloadExpected(UInt64)
        case downloadReceived(UInt64)
        case preparingStarted
        case preparingProgress(Double)
        case readyToInstall
        case installing(terminated: Bool)
        case installsOnQuit(UpdateRelease)
        case installed
        case dismissed
        case focus
        case perform(UpdateAction)
        case checkForUpdates
        case showDetails
        case closeDetails
        case pillAppears
        case pillDisappears

        var description: String {
            switch self {
                case .found(let release, let isDownloaded, let userInitiated):
                    "found(\(release.version.isEmpty ? "no version" : release.version)"
                        + "\(release.isInformationOnly ? ", information only" : ""), downloaded: \(isDownloaded)"
                        + ", user: \(userInitiated))"
                case .installsOnQuit(let release):
                    "installsOnQuit(\(release.version))"
                case .permission: "permission"
                case .startChecking: "startChecking"
                case .notes: "notes"
                case .notFound: "notFound"
                case .failed: "failed"
                case .downloadStarted: "downloadStarted"
                case .downloadExpected(let length): "downloadExpected(\(length))"
                case .downloadReceived(let length): "downloadReceived(\(length))"
                case .preparingStarted: "preparingStarted"
                case .preparingProgress(let progress): "preparingProgress(\(progress))"
                case .readyToInstall: "readyToInstall"
                case .installing(let terminated): "installing(terminated: \(terminated))"
                case .installed: "installed"
                case .dismissed: "dismissed"
                case .focus: "focus"
                case .perform(let action): "perform(.\(action))"
                case .checkForUpdates: "checkForUpdates"
                case .showDetails: "showDetails"
                case .closeDetails: "closeDetails"
                case .pillAppears: "pillAppears"
                case .pillDisappears: "pillDisappears"
            }
        }

        /// Whether the user asks to see the update with this event.
        @MainActor
        func asks(_ updates: Updates) -> Bool {
            switch self {
                case .startChecking, .showDetails, .focus:
                    true
                case .found(_, _, let userInitiated):
                    userInitiated
                case .checkForUpdates:
                    if case .readyToRestart = updates.state { true } else { false }
                default:
                    false
            }
        }
    }

    /// Whether the events include the ones that the user makes to see an
    /// update. Without them, Sparkle checks on its own schedule.
    private(set) var userAsks = true
    /// How many times more often the next event is a call that Sparkle
    /// could make at this step. Higher paces go deeper into an update.
    private(set) var pace = 1
    /// Whether the user presses Install whenever the step offers it.
    private(set) var installs = false

    /// Draws the policy of a test case: its pace, and a random part of the
    /// kinds of events, so that some test cases go deep into a few kinds
    /// (swarm testing). Gives the events that `next` mixes.
    func policy(userAsks: Bool, _ tc: TestCase) throws -> Gen<Event> {
        self.userAsks = userAsks
        pace = try tc.draw(.element(of: [1, 3, 8]), named: "pace")
        installs = try tc.draw(.bool(probability: 0.35), named: "user installs")
        let kinds = Self.kinds(userAsks: userAsks)
        let enabled = try tc.draw(
            .array(of: .bool(probability: 0.6), count: kinds.count...kinds.count),
            named: "kinds of events"
        )
        let chosen = zip(kinds, enabled).filter(\.1).map(\.0)
        return .oneOf(chosen.isEmpty ? kinds : chosen)
    }

    /// The next event, from these sources: any of `events`, an action that
    /// the step offers, as a user answers the buttons on screen, an action
    /// that it does not offer, and, `pace` times, a call that Sparkle could
    /// make at this step.
    func next(_ events: Gen<Event>) -> Gen<Event> {
        let offered = Self.offered(updates.state)
        let answers = installs && offered.contains(.install) ? [.install] : offered
        let others = UpdateAction.allCases.filter { !offered.contains($0) }
        let sparkle = Self.sparkleNext(updates.state, userAsks: userAsks)
        var sources: [Gen<Event>] = [events]
        if !answers.isEmpty { sources.append(.element(of: answers.map { .perform($0) })) }
        if !others.isEmpty { sources.append(.element(of: others.map { .perform($0) })) }
        if !sparkle.isEmpty { sources += Array(repeating: .oneOf(sparkle), count: pace) }
        return .oneOf(sources)
    }

    func apply(_ event: Event) {
        if applyWaiting(event) {
            return
        }
        switch event {
            case .notes:
                updates.notesArrived(Self.notes)
            case .downloadExpected(let length):
                updates.downloadExpected(length)
            case .downloadReceived(let length):
                updates.downloadReceived(length)
            case .preparingStarted:
                updates.preparingStarted()
            case .preparingProgress(let progress):
                updates.preparingProgress(progress)
            case .dismissed:
                updates.dismissed()
            case .focus, .showDetails:
                updates.showDetails()
            case .perform(let action):
                updates.perform(action)
            case .checkForUpdates:
                updates.checkForUpdates()
            case .closeDetails:
                updates.detailsClosed()
            case .pillAppears:
                updates.pillAppeared(true)
            case .pillDisappears:
                // Only a pill that is on screen goes off it.
                if updates.pills > 0 {
                    updates.pillAppeared(false)
                }
            default:
                break
        }
    }

    /// Applies a call from Sparkle that waits for an answer, and records the
    /// answer when it comes. False for any other event.
    private func applyWaiting(_ event: Event) -> Bool {
        let call = answers.make()
        let record: (String) -> Void = { [answers, unowned self] in
            answers.record(call, $0)
            if !callbacks.isEmpty {
                apply(callbacks.removeFirst())
            }
        }
        switch event {
            case .permission:
                updates.askPermission { record($0 ? "true" : "false") }
            case .startChecking:
                updates.startChecking { record("cancel") }
            case .found(let release, let isDownloaded, let userInitiated):
                updates.found(release, isDownloaded: isDownloaded, userInitiated: userInitiated) {
                    record("\($0)")
                }
            case .notFound:
                updates.notFound(message: "Up to date") { record("ack") }
            case .failed:
                updates.failed(message: "Failed") { record("ack") }
            case .downloadStarted:
                updates.downloadStarted { record("cancel") }
            case .readyToInstall:
                updates.readyToInstall { record("\($0)") }
            case .installing(let terminated):
                updates.installing(applicationTerminated: terminated) { record("restart") }
            case .installsOnQuit(let release):
                updates.installsOnQuit(release) { record("restart") }
            case .installed:
                updates.installed { record("ack") }
            default:
                return false
        }
        return true
    }

    /// Whether `answer` is an answer to `action`.
    static func fits(_ answer: String, _ action: UpdateAction) -> Bool {
        switch action {
            case .allowAutomaticChecks: answer == "true"
            case .denyAutomaticChecks: answer == "false"
            case .install: answer == "install" || answer == "restart"
            case .later, .learnMore: answer == "dismiss"
            case .skip: answer == "skip"
            case .cancel: answer == "cancel"
            case .dismiss: answer == "ack"
        }
    }

    /// The actions that the details offer for `state`, as its buttons.
    static func offered(_ state: UpdateState) -> [UpdateAction] {
        switch state {
            case .permission: [.allowAutomaticChecks, .denyAutomaticChecks]
            case .checking, .downloading: [.cancel]
            case .available(let release, _) where release.isInformationOnly:
                [.skip, .later, .learnMore]
            case .available: [.skip, .later, .install]
            case .readyToRestart: [.later, .install]
            case .upToDate, .failed: [.dismiss]
            case .idle, .preparing, .installing: []
        }
    }

    /// The kind of answer that waits, for comparing two runs.
    static func kind(_ pending: Updates.Pending?) -> String {
        switch pending {
            case nil: "none"
            case .permission: "permission"
            case .cancel: "cancel"
            case .choice: "choice"
            case .restart: "restart"
            case .acknowledgement: "acknowledgement"
            case .preview: "preview"
        }
    }

    /// Whether the answer that waits fits the state.
    static func agree(_ state: UpdateState, _ pending: Updates.Pending?) -> Bool {
        switch (state, pending) {
            case (.permission, .permission?), (.checking, .cancel?), (.available, .choice?),
                (.downloading, .cancel?), (.downloading, nil), (.preparing, nil),
                (.readyToRestart, .choice?), (.readyToRestart, .restart?), (.installing, nil),
                (.upToDate, .acknowledgement?), (.failed, .acknowledgement?), (.idle, nil):
                true
            default:
                false
        }
    }
}

// MARK: - Generators

extension Run {
    /// The calls that Sparkle makes after `state` when the update goes on.
    /// With `userAsks` false, none that comes from a check that the user
    /// started. Failures and the end of a session come from the other events.
    static func sparkleNext(_ state: UpdateState, userAsks: Bool) -> [Gen<Event>] {
        let found = Hegel.zip(releases, .bool()).map { release, isDownloaded in
            Event.found(release, isDownloaded: isDownloaded, userInitiated: false)
        }
        switch state {
            case .idle:
                return [.just(.permission), releases.map { .installsOnQuit($0) }, found]
                    + (userAsks ? [.just(.startChecking)] : [])
            case .checking:
                let foundByUser = Hegel.zip(releases, .bool()).map { release, isDownloaded in
                    Event.found(release, isDownloaded: isDownloaded, userInitiated: userAsks)
                }
                return [.just(.notFound), .just(.failed), foundByUser]
            case .available:
                // Sparkle waits for the user, and sends notes from a link.
                return [.just(.notes)]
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
        .optional(.element(of: ["https://example.com/release"]))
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

    /// The notes that arrive from a release's notes link.
    static let notes = ReleaseNotes(markdown: "- Fixes")

    /// A generator for each kind of event. With `userAsks` false, none that
    /// the user makes to see an update.
    static func kinds(userAsks: Bool) -> [Gen<Event>] {
        let simple: [Event] = [
            .permission, .notes, .notFound, .failed, .downloadStarted, .preparingStarted,
            .readyToInstall, .installing(terminated: true), .installing(terminated: false),
            .installed, .dismissed, .pillAppears, .pillDisappears, .closeDetails,
        ]

        var kinds: [Gen<Event>] = simple.map { .just($0) }
        kinds += [
            Hegel.zip(releases, .bool()).map { .found($0, isDownloaded: $1, userInitiated: false) },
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
                Hegel.zip(releases, .bool()).map {
                    .found($0, isDownloaded: $1, userInitiated: true)
                }
            )
        }
        return kinds
    }
}

/// The answers that `Updates` gave to Sparkle, each with the number of the
/// call that waited for it.
@MainActor
final class Answers {
    private(set) var counts: [Int: Int] = [:]
    private(set) var log: [(call: Int, text: String)] = []
    private var last = 0

    var count: Int { log.count }

    /// A new call that waits for an answer.
    func make() -> Int {
        last += 1
        counts[last] = 0
        return last
    }

    func record(_ call: Int, _ text: String) {
        counts[call, default: 0] += 1
        log.append((call, text))
    }
}
