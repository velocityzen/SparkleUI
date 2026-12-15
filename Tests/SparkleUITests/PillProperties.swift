import Foundation
import HegelTesting
import Testing

@testable import SparkleUI

/// The pill of the window presentation while an update goes on: it shows
/// progress, and its popover opens for a step that needs the user.
@Suite(.hegel)
@MainActor
struct PillProperties {
    /// With a pill on screen, progress shows in the pill, without the
    /// popover, until the user opens the details during it: a check that the
    /// user starts, and a download, preparing and installing, also after the
    /// user installs from the popover. The popover then shows the progress,
    /// and no window opens for it.
    @Test
    func progressShowsInThePillUntilTheUserOpensIt() throws {
        try property(
            reaching: [
                "check in the pill", "install in the pill", "installed from the popover",
                "opened during progress",
            ]
        ) { tc in
            let run = Run(presentation: .window)
            for _ in 0..<(try tc.draw(.int(in: 1...2), named: "pills on screen")) {
                run.apply(.pillAppears)
            }
            let events = try run.policy(userAsks: true, tc)
            var opened = false

            for _ in 0..<(try tc.draw(.int(in: 0...40), named: "steps")) {
                // During progress, the user clicks the pill, or closes its
                // popover, as often as the step's own events come.
                let clicks: Gen<Run.Event> = .element(of: [.showDetails, .closeDetails])
                let next =
                    run.updates.state.isProgress
                    ? .oneOf(run.next(events), clicks) : run.next(events)
                let event = try tc.draw(next, named: "event")
                let before = run.updates.state
                let wasShown = run.updates.isPopoverShown
                run.apply(event)
                opened = Self.opened(opened, by: event, from: before, to: run.updates.state)
                guard run.updates.pills > 0, run.updates.state.isProgress else { continue }

                if opened {
                    try tc.event("opened during progress")
                } else if run.updates.state == .checking {
                    try tc.event("check in the pill")
                } else {
                    try tc.event("install in the pill")
                    if wasShown, case .perform(.install) = event {
                        try tc.event("installed from the popover")
                    }
                }
                #expect(run.updates.isPopoverShown == opened, "\(event): opened \(opened)")
                #expect(!run.updates.isWindowShown, "\(event) opened the window")
            }
        }
    }

    /// Whether the user opened the details during the progress that goes on,
    /// after `opened` before `event`, which moved the step from `before` to
    /// `after`: with a click on the pill or the menu item, or a check while
    /// an update is ready to restart. A session that ends, details that
    /// close, and progress that starts after a step with no progress end
    /// it.
    static func opened(
        _ opened: Bool,
        by event: Run.Event,
        from before: UpdateState,
        to after: UpdateState
    ) -> Bool {
        guard after != .idle else { return false }
        if after.isProgress, !before.isProgress { return false }
        switch event {
            case .showDetails, .focus:
                return opened || before != .idle
            case .checkForUpdates:
                if case .readyToRestart = before { return true }
                return opened
            case .closeDetails:
                return false
            default:
                return opened
        }
    }
}
