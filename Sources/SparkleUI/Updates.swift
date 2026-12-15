import AppKit
import Observation
import Sparkle
import os

/// Sparkle's updater, and the update that it offers, shown in a quiet way.
///
/// An update that Sparkle finds on its own schedule opens no window and takes
/// no focus. The app shows it in one of two ways, its `Presentation`: a pill
/// in the app's window, `UpdatePill`, or a shine on the menu bar icon,
/// `menuBarIcon(_:)`, with `UpdateMenuItems` in the menu. The details of an
/// update, with its release notes, open only when the user asks: from the
/// pill, from the menu, or with Check for Updates….
///
/// The app makes one `Updates`, and keeps it while the app runs.
@MainActor
@Observable
public final class Updates {
    /// Where the app shows an update.
    public enum Presentation: Sendable {
        /// The app's window shows `UpdatePill`, and the details open in its
        /// popover. Progress, such as a check or a download, shows in the
        /// pill, and the popover opens for a step that needs the user, such
        /// as a release that is out. While no pill is on screen, the details
        /// that the user asks for open in a window of their own.
        case window
        /// The menu bar icon from `menuBarIcon(_:)` shines while an update
        /// waits, and `UpdateMenuItems` in the menu opens the details in a
        /// window.
        case menuBar
    }

    /// The step of the update that goes on, or `.idle`.
    public internal(set) var state: UpdateState = .idle
    /// Whether Sparkle can check for updates now: not while it checks, and
    /// not when its updater did not start.
    public internal(set) var canCheckForUpdates = false
    /// Whether Sparkle checks for updates on its own, every `checkInterval`.
    public internal(set) var automaticallyChecks = false
    /// Whether Sparkle downloads and installs updates on its own.
    public internal(set) var automaticallyDownloads = false
    /// Whether Sparkle allows automatic downloads: only while automatic checks
    /// are on, and when the app can update itself.
    public internal(set) var allowsAutomaticDownloads = false
    /// How often Sparkle checks for updates on its own, in seconds: a day,
    /// unless the app sets `SUScheduledCheckInterval` in its Info.plist.
    public internal(set) var checkInterval: TimeInterval = 86_400
    /// Why Sparkle's updater did not start, such as a missing
    /// `SUPublicEDKey` in the app's Info.plist, or nil. With no updater, the
    /// app does not check for updates.
    public private(set) var startError: (any Error)?
    /// Where a sweep of light is on the shining menu bar icon, from 0 to 1, or
    /// nil between sweeps.
    public internal(set) var shineSweep: Double?

    public let presentation: Presentation
    /// The app's name, such as "My App".
    public let appName: String
    /// The version of the app that runs, such as "1.2.0".
    public let currentVersion: String

    /// Whether the pill's popover shows the details.
    private(set) var isPopoverShown = false
    /// Whether the details window is open.
    private(set) var isWindowShown = false

    /// What Sparkle waits for in this step: one answer, and only one.
    @ObservationIgnored var pending: Pending?
    /// Whether the user asked for this update session: with Check for
    /// Updates…, or by opening the details.
    @ObservationIgnored var userAsked = false
    /// Whether the user opened the details during the progress that goes
    /// on: with a click on the pill or on the menu item, or with a check
    /// while an update goes on. Until then, a pill shows the progress, such
    /// as a check or a download, without its popover.
    @ObservationIgnored private(set) var detailsOpened = false
    /// Whether the user chose to install the release that is available, so
    /// the app restarts into it once it is ready.
    @ObservationIgnored var userChoseInstall = false
    /// The release of the update session, for the steps after Sparkle finds
    /// it.
    @ObservationIgnored var release: UpdateRelease?
    /// The notes of the release that is available, until `Updates` reads
    /// them: Markdown at once, and HTML when the details show it.
    @ObservationIgnored var unreadNotes: UnreadNotes?
    /// The pills on screen.
    @ObservationIgnored private(set) var pills = 0
    /// Whether the menu bar icon shines.
    @ObservationIgnored var isShining = false
    /// The sweeps of light over the shining icon.
    @ObservationIgnored var sweeps: Task<Void, Never>?
    /// Whether light sweeps over the shining icon.
    var isSweeping: Bool { sweeps != nil }

    @ObservationIgnored private var updater: SPUUpdater?
    @ObservationIgnored private var driver: UpdateDriver?
    @ObservationIgnored private var window: UpdateWindow?
    @ObservationIgnored var observations: [NSKeyValueObservation] = []

    /// Shows or hides the details window. Tests replace it.
    @ObservationIgnored var presentWindow: (Bool) -> Void = { _ in }
    /// Opens the page of a release. Tests replace it.
    @ObservationIgnored var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Starts a check with Sparkle. Tests replace it.
    @ObservationIgnored var startCheck: () -> Void = {}
    /// Reads release notes. Tests replace it.
    @ObservationIgnored var readNotes: (UnreadNotes) -> ReleaseNotes? = { $0.read() }
    /// Whether the user asks for less motion on screen, in the settings of
    /// Accessibility. Tests replace it.
    @ObservationIgnored var reducesMotion: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private static let logger = Logger(subsystem: "SparkleUI", category: "Updates")

    /// Makes Sparkle's updater for the app in `bundle`, and starts it. The
    /// feed and the key that updates are signed with are SUFeedURL and
    /// SUPublicEDKey in the app's Info.plist.
    public convenience init(presentation: Presentation, bundle: Bundle = .main) {
        self.init(
            presentation: presentation,
            appName: bundle.appName,
            currentVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String ?? ""
        )

        let window = UpdateWindow(updates: self)
        self.window = window
        presentWindow = { [weak window] isShown in
            if isShown {
                window?.show()
            } else {
                window?.hide()
            }
        }

        #if DEBUG
            if let name = UserDefaults.standard.string(forKey: "SparkleUISimulate") {
                startSimulation(UpdateScenario(rawValue: name))
                return
            }
        #endif

        let driver = UpdateDriver(updates: self)
        let updater = SPUUpdater(
            hostBundle: bundle,
            applicationBundle: bundle,
            userDriver: driver,
            delegate: driver
        )
        self.driver = driver
        self.updater = updater
        startCheck = { [weak updater] in updater?.checkForUpdates() }
        observe(updater)

        do {
            try updater.start()
        } catch {
            startError = error
            Self.logger.error(
                "Sparkle's updater did not start: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Updates with no Sparkle in them, for previews and tests.
    init(presentation: Presentation, appName: String, currentVersion: String) {
        self.presentation = presentation
        self.appName = appName
        self.currentVersion = currentVersion
    }

    // MARK: - The user

    /// Checks for updates now, as the user asked: Check for Updates…. If an
    /// update is ready, it shows the update instead.
    public func checkForUpdates() {
        if case .readyToRestart = state {
            showDetails()
            return
        }
        // While no update goes on, Sparkle shows the check that it starts,
        // through `startChecking`. A check that Sparkle does not start
        // leaves no request behind, for a step that Sparkle starts later
        // on its own.
        if state != .idle {
            userAsked = true
        }
        startCheck()
    }

    /// Shows the details of the step: in the pill's popover, or in the
    /// details window.
    public func showDetails() {
        guard state != .idle else { return }
        userAsked = true
        detailsOpened = true
        refresh()
    }

    /// Answers the step. An action that the step does not wait for does
    /// nothing.
    public func perform(_ action: UpdateAction) {
        guard let pending else { return }

        switch (action, pending) {
            case (_, .preview):
                previewPerform(action)

            case (.allowAutomaticChecks, .permission(let reply)):
                answer(.idle) { reply(true) }
            case (.denyAutomaticChecks, .permission(let reply)):
                answer(.idle) { reply(false) }

            case (.cancel, .cancel(let cancel)):
                answer(.idle, cancel)

            case (.install, .choice(let reply)):
                switch state {
                    case .available(let release, _) where release.isInformationOnly:
                        break
                    case .available(let release, let isDownloaded):
                        userChoseInstall = true
                        answer(
                            isDownloaded
                                ? .installing(release)
                                : .downloading(release, received: 0, expected: nil)
                        ) {
                            reply(.install)
                        }
                    default:
                        answer(.installing(knownRelease)) { reply(.install) }
                }
            case (.install, .restart(let restart)):
                answer(.installing(knownRelease), restart)

            case (.later, .choice(let reply)):
                answer(.idle) { reply(.dismiss) }
            case (.later, .restart):
                // The update still installs when the app quits.
                answer(.idle) {}

            case (.skip, .choice(let reply)):
                guard case .available = state else { return }
                answer(.idle) { reply(.skip) }

            case (.learnMore, .choice(let reply)):
                guard case .available(let release, _) = state, release.isInformationOnly else {
                    return
                }
                answer(.idle) {
                    if let url = release.infoURL, url.isWebOrMailLink {
                        openURL(url)
                    }
                    reply(.dismiss)
                }

            case (.dismiss, .acknowledgement(let acknowledgement)):
                answer(.idle, acknowledgement)

            default:
                break
        }
    }

    /// The user closed the details. A message closes with them, and a check
    /// stops. An update that waits keeps waiting, and the icon keeps its
    /// shine.
    func detailsClosed() {
        userAsked = false
        detailsOpened = false
        switch state {
            case .checking:
                perform(.cancel)
            case .upToDate, .failed:
                perform(.dismiss)
            default:
                refresh()
        }
    }

    /// Turns automatic checks on or off, as a settings view asks.
    public func setAutomaticallyChecks(_ isOn: Bool) {
        if let updater {
            updater.automaticallyChecksForUpdates = isOn
        } else {
            automaticallyChecks = isOn
        }
    }

    /// Turns automatic downloads on or off, as a settings view asks.
    public func setAutomaticallyDownloads(_ isOn: Bool) {
        if let updater {
            updater.automaticallyDownloadsUpdates = isOn
        } else {
            automaticallyDownloads = isOn
        }
    }

    /// A pill came on screen, or went off it.
    func pillAppeared(_ appeared: Bool) {
        pills += appeared ? 1 : -1
        refresh()
    }

    // MARK: - Steps

    /// What Sparkle waits for, and how to answer it.
    enum Pending {
        case permission((Bool) -> Void)
        case cancel(() -> Void)
        case choice((UpdateChoice) -> Void)
        case restart(() -> Void)
        case acknowledgement(() -> Void)
        /// A preview, which answers by moving to the next step on its own.
        case preview
    }

    /// The release of the update session, or one with no version for an
    /// update that Sparkle downloaded in an earlier session.
    var knownRelease: UpdateRelease {
        release ?? UpdateRelease(version: "")
    }

    func move(to state: UpdateState, pending: Pending?) {
        // Progress that starts, such as the download that Install starts,
        // shows in a pill until the user opens it.
        if state.isProgress, !self.state.isProgress {
            detailsOpened = false
        }
        self.state = state
        self.pending = pending
        if let release = state.release {
            self.release = release
        }
        refresh()
    }

    /// Moves to `state`, and then gives Sparkle the answer, once.
    func answer(_ state: UpdateState, _ reply: () -> Void) {
        move(to: state, pending: nil)
        reply()
    }

    /// Shows the step where the user can see it: the window or the popover
    /// only when the user asked, and the shine while an update waits, with
    /// sweeps of light unless the user asks for less motion.
    func refresh() {
        if state == .idle {
            userAsked = false
            detailsOpened = false
            userChoseInstall = false
            release = nil
        }

        let inPill = presentation == .window && pills > 0
        // The pill shows progress, such as a check or a download, until the
        // user opens its popover. The popover opens for a step that needs
        // the user, such as a release that is out.
        let progressInPill = inPill && state.isProgress && !detailsOpened
        let wantsDetails = userAsked && state != .idle && !progressInPill
        // Before the details show, so that they open with the notes.
        readUnreadNotes(includingHTML: wantsDetails)
        if isPopoverShown != (wantsDetails && inPill) {
            isPopoverShown = wantsDetails && inPill
        }
        if isWindowShown != (wantsDetails && !inPill) {
            isWindowShown = wantsDetails && !inPill
            presentWindow(isWindowShown)
        }

        updateShine()
    }
}

/// An answer to Sparkle about an update: SPUUserUpdateChoice, without Sparkle.
enum UpdateChoice: Equatable, Sendable {
    case install
    case dismiss
    case skip
}

extension Bundle {
    /// The app's name, as Finder shows it.
    var appName: String {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
    }
}
