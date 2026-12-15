import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// `Updates` driven by any order of Sparkle's calls and the user's actions:
/// the calls that Sparkle makes, and also orders that it does not make, so
/// a mistake in Sparkle's order cannot break the app.
@Suite(.hegel)
@MainActor
struct UpdatesProperties {
    /// Each answer that Sparkle waits for comes at most once. An action
    /// answers only the step that it is for, with the answer that fits it,
    /// and a step that offers the action answers it. Install never answers a
    /// release that the app cannot install. The state and the answer that
    /// waits always agree.
    @Test
    func answersComeOnceAndFitTheAction() throws {
        try property(
            reaching: ["answered", "answered install", "answered later", "restart"],
            // Rare paths, which a run of 100 cases does not always take.
            reachingAfter: ["information only refused": 1_000, "ready after install": 1_000]
        ) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")

            for _ in 0..<steps {
                let event = try tc.draw(run.next(events), named: "event")
                let step = Step(run)
                run.apply(event)
                let new = Array(run.answers.log.dropFirst(step.answers))

                #expect(run.answers.counts.values.allSatisfy { $0 <= 1 }, "an answer came twice")
                #expect(
                    Run.agree(run.updates.state, run.updates.pending),
                    "the state and the answer disagree"
                )
                switch event {
                    case .perform(let action):
                        try checkAnswer(to: action, step, new, run, tc)
                    case .closeDetails:
                        // Closing stops a check and closes a message. Nothing
                        // else.
                        #expect(new.allSatisfy { $0.text == "cancel" || $0.text == "ack" })
                    case .readyToInstall:
                        #expect(new.allSatisfy { $0.text == "install" })
                        if !new.isEmpty { try tc.event("ready after install") }
                    case .installed:
                        #expect(new.allSatisfy { $0.text == "ack" })
                    default:
                        #expect(new.isEmpty, "\(event) answered \(new.map(\.text))")
                }
            }
        }
    }

    /// What `Updates` was before a step.
    @MainActor
    struct Step {
        let state: UpdateState
        let pending: Updates.Pending?
        let answers: Int
        let urls: Int

        init(_ run: Run) {
            state = run.updates.state
            pending = run.updates.pending
            answers = run.answers.count
            urls = run.urls.count
        }
    }

    /// The checks of `answersComeOnceAndFitTheAction` after the user's
    /// `action`, which gave the answers in `new`.
    private func checkAnswer(
        to action: UpdateAction,
        _ before: Step,
        _ new: [(call: Int, text: String)],
        _ run: Run,
        _ tc: TestCase
    ) throws {
        #expect(new.count <= 1)
        if let answer = new.first {
            try tc.event("answered")
            #expect(Run.fits(answer.text, action), "\(action) answered \(answer.text)")
            #expect(run.updates.state != before.state)
            if answer.text == "install" { try tc.event("answered install") }
            if action == .later { try tc.event("answered later") }
            if answer.text == "restart" { try tc.event("restart") }
        }
        if case .available(let release, _) = before.state, release.isInformationOnly,
            action == .install
        {
            try tc.event("information only refused")
            #expect(new.isEmpty)
            #expect(run.updates.state == before.state)
        }
        if before.pending != nil, Run.offered(before.state).contains(action) {
            #expect(run.updates.state != before.state, "\(action) did not answer \(before.state)")
        }
        // Only a web page or an email address opens.
        let page = before.state.release?.infoURL
        let opensPage =
            action == .learnMore && !new.isEmpty
            && ["http", "https", "mailto"].contains(page?.scheme?.lowercased())
        #expect(run.urls.count == before.urls + (opensPage ? 1 : 0))
    }

    /// An update that Sparkle finds on its own schedule opens no window and
    /// no popover. When the user asks, the details show: in the pill's
    /// popover while a pill is on screen in the window presentation, and in
    /// the window otherwise, but for progress while a pill is on screen,
    /// which the pill shows. Closing them hides them, and nothing shows while
    /// no update goes on. `PillProperties` reaches the popover more often,
    /// with a pill on screen in each case.
    @Test
    func detailsShowOnlyWhenTheUserAsks() throws {
        try property(
            reaching: ["scheduled only", "user asked", "in the window", "closed"]
        ) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            for _ in 0..<(try tc.draw(.int(in: 0...2), named: "pills on screen")) {
                run.apply(.pillAppears)
            }
            let userAsks = try tc.draw(.bool(), named: "user asks")
            if !userAsks { try tc.event("scheduled only") }
            let events = try run.policy(userAsks: userAsks, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")

            for _ in 0..<steps {
                // A user who asks opens the details with the pill or the menu
                // item, or closes them, as often as the step's own events come.
                let clicks: Gen<Run.Event> = .element(of: [.showDetails, .closeDetails])
                let next: Gen<Run.Event> =
                    userAsks ? .oneOf(run.next(events), clicks) : run.next(events)
                let event = try tc.draw(next, named: "event")
                run.apply(event)
                let updates = run.updates

                #expect(!(updates.isWindowShown && updates.isPopoverShown))
                if updates.isPopoverShown {
                    #expect(updates.presentation == .window && updates.pills > 0)
                }
                if updates.state == .idle {
                    #expect(!updates.isWindowShown && !updates.isPopoverShown)
                }
                if !userAsks {
                    #expect(
                        !updates.isWindowShown && !updates.isPopoverShown,
                        "\(event) showed the details"
                    )
                }

                let inPill = updates.presentation == .window && updates.pills > 0
                if event.asks(run.updates), updates.state != .idle,
                    !(inPill && updates.state.isProgress)
                {
                    try tc.event("user asked")
                    try tc.event(inPill ? "in the popover" : "in the window")
                    #expect(
                        inPill ? updates.isPopoverShown : updates.isWindowShown,
                        "\(event) did not show the details"
                    )
                }
                if case .closeDetails = event {
                    try tc.event("closed")
                    #expect(!updates.isWindowShown && !updates.isPopoverShown)
                }
            }
        }
    }

    /// The menu bar icon shines while an update or a question waits for the
    /// user, and only in the menu bar presentation.
    @Test
    func iconShinesWhileAnUpdateWaits() throws {
        try property(reaching: ["shines"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...30), named: "steps")
            for _ in 0..<steps {
                run.apply(try tc.draw(run.next(events), named: "event"))
                // An update, or a question, waits for the user.
                let waits =
                    switch run.updates.state {
                        case .permission, .available, .readyToRestart: true
                        default: false
                    }
                let shines = run.updates.presentation == .menuBar && waits
                if shines { try tc.event("shines") }
                #expect(run.updates.isShining == shines)
            }
        }
    }

    /// Light sweeps over the icon while it shines, unless the user asks for
    /// less motion: then the icon shines with no sweep.
    @Test
    func lightSweepsUnlessTheUserAsksForLessMotion() throws {
        try property(reaching: ["sweeps", "shines with no sweep"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let lessMotion = try tc.draw(.bool(), named: "less motion")
            run.updates.reducesMotion = { lessMotion }
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...30), named: "steps")
            for _ in 0..<steps {
                run.apply(try tc.draw(run.next(events), named: "event"))
                let updates = run.updates
                if updates.isSweeping { try tc.event("sweeps") }
                if updates.isShining, lessMotion { try tc.event("shines with no sweep") }
                #expect(updates.isSweeping == (updates.isShining && !lessMotion))
                #expect(!lessMotion || updates.shineSweep == nil)
            }
        }
    }

    /// Check for Updates… starts one check with Sparkle, and nothing else
    /// starts one. While an update is ready, it shows the update instead.
    @Test
    func checkForUpdatesStartsOneCheck() throws {
        try property(reaching: ["check started", "ready update shown"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            for _ in 0..<steps {
                // The user checks more often than in a mix of every event,
                // also while an update is ready.
                let event = try tc.draw(
                    .oneOf(run.next(events), .just(.checkForUpdates)),
                    named: "event"
                )
                let state = run.updates.state
                let checks = run.checks
                run.apply(event)

                guard case .checkForUpdates = event else {
                    #expect(run.checks == checks, "\(event) started a check")
                    continue
                }
                if case .readyToRestart = state {
                    try tc.event("ready update shown")
                    #expect(run.checks == checks, "a check started while an update is ready")
                    #expect(run.updates.state == state)
                } else {
                    try tc.event("check started")
                    #expect(run.checks == checks + 1)
                }
            }
        }
    }
}
