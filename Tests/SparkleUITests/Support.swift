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
    /// The notes that `Updates` read, in turn.
    private(set) var reads: [UnreadNotes] = []
    /// The events that Sparkle sends from inside its replies, one for each
    /// answer that `Updates` gives, as Sparkle can.
    var callbacks: [Event] = []

    init(presentation: Updates.Presentation) {
        updates = Updates(presentation: presentation, appName: "My App", currentVersion: "1.2.0")
        updates.openURL = { [unowned self] in urls.append($0) }
        updates.startCheck = { [unowned self] in checks += 1 }
        updates.presentWindow = { [unowned self] in windowCalls.append($0) }
        // The same in each run, whatever the Mac's settings.
        updates.reducesMotion = { false }
        updates.readNotes = { [unowned self] in
            reads.append($0)
            return Self.notes
        }
    }

    /// Whether the details show, in the pill's popover or in the window.
    var detailsShown: Bool {
        updates.isPopoverShown || updates.isWindowShown
    }

    /// Release notes as they arrive: Markdown, which `Updates` reads at
    /// once, or HTML, which waits for the details.
    enum Notes: CaseIterable, CustomStringConvertible {
        case markdown
        case html

        var unread: UnreadNotes {
            // The text has text, so the notes are not nil.
            UnreadNotes("- Fixes", format: self == .html ? "html" : "markdown")!
        }

        var description: String { self == .html ? "HTML" : "Markdown" }
    }

    /// A call from Sparkle, or an action of the user.
    enum Event: CustomStringConvertible {
        case permission
        case startChecking
        case found(UpdateRelease, notes: Notes?, isDownloaded: Bool, userInitiated: Bool)
        case notes(Notes)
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
                case .found(let release, let notes, let isDownloaded, let userInitiated):
                    "found(\(release.version.isEmpty ? "no version" : release.version)"
                        + "\(release.isInformationOnly ? ", information only" : "")"
                        + "\(notes.map { ", notes in \($0)" } ?? ""), downloaded: \(isDownloaded)"
                        + ", user: \(userInitiated))"
                case .installsOnQuit(let release):
                    "installsOnQuit(\(release.version))"
                case .permission: "permission"
                case .startChecking: "startChecking"
                case .notes(let notes): "notes(\(notes))"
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
                case .found(_, _, _, let userInitiated):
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
            case .notes(let notes):
                updates.notesArrived(notes.unread)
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
            case .found(let release, let notes, let isDownloaded, let userInitiated):
                updates.found(
                    release,
                    notes: notes?.unread,
                    isDownloaded: isDownloaded,
                    userInitiated: userInitiated
                ) { record("\($0)") }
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
