import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// The pill of the window presentation while an update goes on: it shows
/// progress with no details, and its popover opens for a step that needs the
/// user.
@Suite(.hegel)
@MainActor
struct PillProperties {
    /// With a pill on screen, progress shows in the pill only: a check that
    /// the user starts, and a download, preparing and installing, also after
    /// the user installs from the popover. No popover and no window show
    /// during progress, whatever the user clicks or chooses. When the user
    /// asks at a step that needs the user, the popover shows it.
    @Test
    func progressShowsInThePillOnly() throws {
        try property(
            reaching: [
                "check in the pill", "install in the pill", "installed from the popover",
                "asked during progress", "asked at a step for the user",
            ]
        ) { tc in
            let run = Run(presentation: .window)
            for _ in 0..<(try tc.draw(.int(in: 1...2), named: "pills on screen")) {
                run.apply(.pillAppears)
            }
            let events = try run.policy(userAsks: true, tc)

            for _ in 0..<(try tc.draw(.int(in: 0...40), named: "steps")) {
                // During progress, the user clicks the pill, chooses Check for
                // Updates…, or closes the details, as often as the step's own
                // events come. At other steps, the user clicks the pill as
                // often, so that the popover shows for an install.
                let asks: Gen<Run.Event> = .element(of: [
                    .showDetails, .focus, .checkForUpdates, .closeDetails,
                ])
                let next: Gen<Run.Event> = .oneOf(
                    run.next(events),
                    run.updates.state.isProgress ? asks : .just(.showDetails)
                )
                let event = try tc.draw(next, named: "event")
                let wasProgress = run.updates.state.isProgress
                let wasShown = run.updates.isPopoverShown
                run.apply(event)
                guard run.updates.pills > 0, run.updates.state != .idle else { continue }

                guard run.updates.state.isProgress else {
                    if event.asks(run.updates) {
                        try tc.event("asked at a step for the user")
                        #expect(run.updates.isPopoverShown, "\(event) did not open the popover")
                        #expect(!run.updates.isWindowShown, "\(event) opened the window")
                    }
                    continue
                }
                try tc.event(
                    run.updates.state == .checking ? "check in the pill" : "install in the pill"
                )
                if wasShown, case .perform(.install) = event {
                    try tc.event("installed from the popover")
                }
                if wasProgress, event.asks(run.updates) {
                    try tc.event("asked during progress")
                }
                #expect(!run.updates.isPopoverShown, "\(event) opened the popover")
                #expect(!run.updates.isWindowShown, "\(event) opened the window")
            }
        }
    }

    /// The pill's × shows at the steps whose details offer Cancel, a check
    /// and a download, and at no other step.
    @Test
    func cancelShowsWhereTheStepCanStop() throws {
        try property(reaching: ["can cancel", "cannot cancel"]) { tc in
            let state = try tc.draw(Run.states, named: "state")
            try tc.event(state.canCancel ? "can cancel" : "cannot cancel")
            #expect(state.canCancel == Run.offered(state).contains(.cancel))
        }
    }
}
