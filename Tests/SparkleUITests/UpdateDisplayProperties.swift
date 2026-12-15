import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// What `Updates` shows of a session: the details, the window and the
/// shine of the icon.
@Suite(.hegel)
@MainActor
struct UpdateDisplayProperties {
    /// A step that Sparkle starts on its own, while no update goes on,
    /// shows no details: also after a Check for Updates… that Sparkle did
    /// not start.
    @Test
    func idleLeavesNoRequestBehind() throws {
        try property(reaching: ["started by Sparkle", "after an ignored check"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            var ignoredCheck = false
            for _ in 0..<steps {
                // The user checks often, and Sparkle starts no check for it.
                let event = try tc.draw(
                    .oneOf(run.next(events), .just(.checkForUpdates)),
                    named: "event"
                )
                let wasIdle = run.updates.state == .idle
                run.apply(event)

                if wasIdle, case .checkForUpdates = event { ignoredCheck = true }
                guard wasIdle, run.updates.state != .idle, !Self.isUsers(event) else { continue }
                try tc.event("started by Sparkle")
                if ignoredCheck { try tc.event("after an ignored check") }
                #expect(
                    !run.updates.isWindowShown && !run.updates.isPopoverShown,
                    "\(event) showed the details"
                )
            }
        }
    }

    /// Whether the user asks for the update session with `event`.
    private static func isUsers(_ event: Run.Event) -> Bool {
        switch event {
            case .startChecking, .showDetails, .focus, .checkForUpdates: true
            case .found(_, _, _, let userInitiated): userInitiated
            default: false
        }
    }

    /// The window opens and closes in turn: its first call opens it, no two
    /// calls in a row do the same, and the last call is where it is.
    @Test
    func windowOpensAndClosesInTurn() throws {
        try property(reaching: ["opened", "closed"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            for _ in 0..<steps {
                run.apply(try tc.draw(run.next(events), named: "event"))

                let calls = run.windowCalls
                if calls.contains(true) { try tc.event("opened") }
                if calls.contains(false) { try tc.event("closed") }
                #expect(calls.first != false, "the window closed before it opened")
                #expect(zip(calls, calls.dropFirst()).allSatisfy { $0 != $1 }, "\(calls)")
                #expect((calls.last ?? false) == run.updates.isWindowShown)
            }
        }
    }

    /// The two presentations differ only in where they show an update: the
    /// same calls from Sparkle and the user give the same steps, the same
    /// answers and the same pages opened.
    @Test
    func presentationsAgreeOnTheSteps() throws {
        try property(reaching: ["answered"]) { tc in
            let window = Run(presentation: .window)
            let menuBar = Run(presentation: .menuBar)
            let events = try window.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            for _ in 0..<steps {
                let event = try tc.draw(window.next(events), named: "event")
                window.apply(event)
                menuBar.apply(event)

                if window.answers.count > 0 { try tc.event("answered") }
                #expect(window.updates.state == menuBar.updates.state)
                #expect(Run.kind(window.updates.pending) == Run.kind(menuBar.updates.pending))
                #expect(window.answers.log.map(\.text) == menuBar.answers.log.map(\.text))
                #expect(window.urls == menuBar.urls)
                #expect(window.checks == menuBar.checks)
            }
        }
    }

    // The draws wait for the main actor, which the other suites' properties
    // hold for their whole run: in a run of 10,000 cases, minutes. That wait
    // is not slow generation. Alone, 10,000 cases take seconds.
    /// The icon has no sweep of light while it does not shine, also after
    /// a shine stops before its task first runs, and a sweep from 0 to 1
    /// while it shines.
    @Test(.hegel(suppressHealthChecks: .tooSlow))
    func sweepIsNilWhileTheIconDoesNotShine() async throws {
        // Hegel runs an async body on its own executor: the body asks for
        // the main actor, where `Updates` and its shine run.
        try await property(reaching: ["shine stopped"]) { @MainActor tc in
            let run = Run(presentation: .menuBar)
            let events = try run.policy(userAsks: true, tc)
            let steps = try tc.draw(.int(in: 0...20), named: "steps")
            for _ in 0..<steps {
                let wasShining = run.updates.isShining
                run.apply(try tc.draw(run.next(events), named: "event"))
                // The shine's task runs on the main actor, between events.
                for _ in 0..<3 {
                    await Task.yield()
                }

                if run.updates.isShining {
                    let sweep = run.updates.shineSweep
                    #expect(sweep.map { (0...1).contains($0) } ?? true)
                } else {
                    if wasShining { try tc.event("shine stopped") }
                    #expect(run.updates.shineSweep == nil)
                }
            }
        }
    }
}

/// The answers that `Updates` gives Sparkle.
@Suite(.hegel)
@MainActor
struct UpdateAnswerProperties {
    /// Learn More answers only a release that the app cannot install: it
    /// opens the release's page, when it is a web page or an email address,
    /// and closes the update. For a release that the app can install, it
    /// does nothing.
    @Test
    func learnMoreAnswersOnlyAnInformationOnlyRelease() throws {
        try property(reaching: ["information only", "installable", "page not opened"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let release = try tc.draw(Run.releases, named: "release")
            let isDownloaded = try tc.draw(.bool(), named: "downloaded")
            run.apply(.found(release, notes: nil, isDownloaded: isDownloaded, userInitiated: false))
            let state = run.updates.state

            run.apply(.perform(.learnMore))

            if release.isInformationOnly {
                try tc.event("information only")
                #expect(run.answers.log.map(\.text) == ["dismiss"])
                let opens = release.infoURL.map {
                    ["http", "https", "mailto"].contains($0.scheme?.lowercased())
                }
                if opens == false { try tc.event("page not opened") }
                #expect(run.urls == (opens == true ? [release.infoURL].compactMap { $0 } : []))
                #expect(run.updates.state == .idle)
            } else {
                try tc.event("installable")
                #expect(run.answers.log.isEmpty)
                #expect(run.urls.isEmpty)
                #expect(run.updates.state == state)
            }
        }
    }

    /// A reply that calls back into `Updates`, as Sparkle's replies can,
    /// still gets each answer once, and leaves the state and the answer that
    /// waits in agreement.
    @Test
    func repliesThatCallBackKeepTheAnswersOnce() throws {
        try property(reaching: ["called back"]) { tc in
            let run = Run(
                presentation: try tc.draw(.element(of: [.window, .menuBar]), named: "presentation")
            )
            let events = try run.policy(userAsks: true, tc)
            let callback = Gen<Run.Event>.oneOf(Run.kinds(userAsks: true))
            run.callbacks = try tc.draw(.array(of: callback, count: 0...8), named: "callbacks")
            let callbacks = run.callbacks.count
            let steps = try tc.draw(.int(in: 0...40), named: "steps")
            for _ in 0..<steps {
                run.apply(try tc.draw(run.next(events), named: "event"))

                if run.callbacks.count < callbacks { try tc.event("called back") }
                #expect(run.answers.counts.values.allSatisfy { $0 <= 1 }, "an answer came twice")
                #expect(
                    Run.agree(run.updates.state, run.updates.pending),
                    "the state and the answer disagree"
                )
            }
        }
    }
}
