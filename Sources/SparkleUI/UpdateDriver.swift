import AppKit
import Sparkle

/// Sparkle's user driver: it gives each step of an update to `Updates`, in
/// place of Sparkle's windows. It is Sparkle's updater delegate too, for an
/// update that Sparkle downloads on its own. Sparkle calls it on the main
/// thread.
@MainActor
final class UpdateDriver: NSObject {
    private weak var updates: Updates?

    init(updates: Updates) {
        self.updates = updates
    }

    /// The message of an error, with its suggestion when it has one.
    static func message(_ error: Error) -> String {
        let error = error as NSError
        return [error.localizedDescription, error.localizedRecoverySuggestion]
            .compactMap { $0 }
            .joined(separator: " ")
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
            isDownloaded: state.stage != .notDownloaded,
            userInitiated: state.userInitiated
        ) { choice in
            switch choice {
                case .install: reply(.install)
                case .dismiss: reply(.dismiss)
                case .skip: reply(.skip)
            }
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        let encoding = downloadData.textEncodingName.flatMap { name -> String.Encoding? in
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard encoding != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        }
        guard let text = String(data: downloadData.data, encoding: encoding ?? .utf8) else {
            return
        }

        let isHTML =
            downloadData.mimeType?.hasPrefix("text/html") == true
            || ["html", "htm"].contains(downloadData.url.pathExtension.lowercased())
        if let notes = ReleaseNotes(text, format: isHTML ? "html" : "markdown") {
            updates?.notesArrived(notes)
        }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        // The update shows without notes.
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let error = error as NSError
        updates?.notFound(
            message: error.localizedRecoverySuggestion ?? error.localizedDescription,
            acknowledgement: acknowledgement
        )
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
        updates?.readyToInstall { choice in
            switch choice {
                case .install: reply(.install)
                case .dismiss: reply(.dismiss)
                case .skip: reply(.skip)
            }
        }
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

extension UpdateRelease {
    init(_ item: SUAppcastItem) {
        self.init(
            version: item.displayVersionString,
            date: item.date,
            size: item.contentLength > 0 ? item.contentLength : nil,
            notes: ReleaseNotes(item.itemDescription, format: item.itemDescriptionFormat),
            isInformationOnly: item.isInformationOnlyUpdate,
            infoURL: item.infoURL
        )
    }
}

extension ReleaseNotes {
    /// Notes from an appcast: Markdown and plain text as they are, and HTML
    /// as its text. Sparkle reads notes with no format as HTML. Nil when there
    /// is no text.
    init?(_ text: String?, format: String?) {
        guard let text, !text.isEmpty else { return nil }
        if format == "markdown" || format == "plain-text" {
            self.init(markdown: text)
            return
        }

        let html = try? NSAttributedString(
            data: Data(text.utf8),
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
            ],
            documentAttributes: nil
        )
        self.init(markdown: html?.string ?? text)
    }
}
