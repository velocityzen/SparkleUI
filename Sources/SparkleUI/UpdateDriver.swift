import AppKit
import Sparkle
import os

/// Sparkle's user driver: it gives each step of an update to `Updates`, in
/// place of Sparkle's windows. It is Sparkle's updater delegate too, for an
/// update that Sparkle downloads on its own. Sparkle calls it on the main
/// thread.
@MainActor
final class UpdateDriver: NSObject {
    private weak var updates: Updates?

    private static let logger = Logger(subsystem: "SparkleUI", category: "Driver")

    init(updates: Updates) {
        self.updates = updates
    }

    /// The message of an error, with its suggestion when it has one that
    /// says more.
    static func message(_ error: Error) -> String {
        let error = error as NSError
        var parts = [error.localizedDescription, error.localizedRecoverySuggestion ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if parts.count == 2, parts[0] == parts[1] {
            parts.removeLast()
        }
        return parts.joined(separator: " ")
    }

    /// The message of an error that says that no update is found: its
    /// suggestion, such as "My App 1.2.0 is the newest version.", with no
    /// white space at its ends. The title of the step says that the app is
    /// up to date, as the description does. An error with no suggestion
    /// gives its description.
    static func notFoundMessage(_ error: Error) -> String {
        let error = error as NSError
        let suggestion = (error.localizedRecoverySuggestion ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return suggestion.isEmpty
            ? error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            : suggestion
    }
}

extension UpdateDriver: @MainActor SPUUserDriver {
    func show(
        _ request: SPUUpdatePermissionRequest,
        reply: @escaping (SUUpdatePermissionResponse) -> Void
    ) {
        updates?.askPermission { allowed in
            reply(
                SUUpdatePermissionResponse(automaticUpdateChecks: allowed, sendSystemProfile: false)
            )
        }
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        updates?.startChecking(cancel: cancellation)
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        updates?.found(
            UpdateRelease(appcastItem),
            notes: UnreadNotes(appcastItem),
            isDownloaded: state.stage.isDownloaded,
            userInitiated: state.userInitiated
        ) { reply(SPUUserUpdateChoice($0)) }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        if let notes = UnreadNotes(
            data: downloadData.data,
            url: downloadData.url,
            textEncodingName: downloadData.textEncodingName,
            mimeType: downloadData.mimeType
        ) {
            updates?.notesArrived(notes)
        }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        // The update shows without notes.
        Self.logger.notice(
            "The release notes did not download: \(error.localizedDescription, privacy: .public)"
        )
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        updates?.notFound(message: Self.notFoundMessage(error), acknowledgement: acknowledgement)
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        updates?.failed(message: Self.message(error), acknowledgement: acknowledgement)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        updates?.downloadStarted(cancel: cancellation)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        updates?.downloadExpected(expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        updates?.downloadReceived(length)
    }

    func showDownloadDidStartExtractingUpdate() {
        updates?.preparingStarted()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        updates?.preparingProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        updates?.readyToInstall { reply(SPUUserUpdateChoice($0)) }
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        updates?.installing(
            applicationTerminated: applicationTerminated,
            retry: retryTerminatingApplication
        )
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void)
    {
        updates?.installed(acknowledgement: acknowledgement)
    }

    func showUpdateInFocus() {
        // The user checked for updates while an update goes on.
        updates?.showDetails()
    }

    func dismissUpdateInstallation() {
        updates?.dismissed()
    }
}

extension UpdateDriver: @MainActor SPUUpdaterDelegate {
    /// An update that Sparkle downloaded on its own installs when the app
    /// quits. Until then, the app offers to restart into it.
    func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        updates?.installsOnQuit(UpdateRelease(item), restart: immediateInstallHandler)
        return true
    }
}

/// What `UpdateRelease` reads from an appcast item: SUAppcastItem, or an
/// item of a test.
protocol AppcastItem {
    var displayVersionString: String { get }
    var date: Date? { get }
    var contentLength: UInt64 { get }
    var isInformationOnlyUpdate: Bool { get }
    var infoURL: URL? { get }
    var itemDescription: String? { get }
    var itemDescriptionFormat: String? { get }
}

extension SUAppcastItem: AppcastItem {}

extension UpdateRelease {
    /// The release of an appcast item, with no notes: `UnreadNotes(item)`
    /// gives them. A length of 0 is a size that is not known.
    init(_ item: some AppcastItem) {
        self.init(
            version: item.displayVersionString,
            date: item.date,
            size: item.contentLength > 0 ? item.contentLength : nil,
            isInformationOnly: item.isInformationOnlyUpdate,
            infoURL: item.infoURL
        )
    }
}

extension UnreadNotes {
    /// The notes in the description of an appcast item, if it has text.
    init?(_ item: some AppcastItem) {
        self.init(item.itemDescription, format: item.itemDescriptionFormat)
    }
}

extension SPUUserUpdateChoice {
    init(_ choice: UpdateChoice) {
        switch choice {
            case .install: self = .install
            case .dismiss: self = .dismiss
            case .skip: self = .skip
        }
    }
}

extension SPUUserUpdateStage {
    /// Whether Sparkle downloaded the update: at each stage after the first.
    var isDownloaded: Bool {
        switch self {
            case .notDownloaded: false
            case .downloaded, .installing: true
            @unknown default: true
        }
    }
}
