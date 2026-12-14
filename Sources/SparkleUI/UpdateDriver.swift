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
        if let notes = ReleaseNotes(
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
    /// as its text, with each paragraph and each item of a list an item.
    /// Sparkle reads notes with no format as HTML. The name of a format can
    /// be in any letter case. Nil when there is no text.
    init?(_ text: String?, format: String?) {
        guard let text, !text.allSatisfy(\.isWhitespace) else { return nil }
        let notes: ReleaseNotes
        switch format?.lowercased() {
            case "markdown", "plain-text":
                notes = ReleaseNotes(markdown: text)
            default:
                let html = try? NSAttributedString(
                    data: Data(text.utf8),
                    options: [
                        .documentType: NSAttributedString.DocumentType.html,
                        .characterEncoding: String.Encoding.utf8.rawValue,
                    ],
                    documentAttributes: nil
                )
                notes = ReleaseNotes(markdown: html.map(Self.markdown) ?? text)
        }
        guard notes.title != nil || !notes.sections.isEmpty else { return nil }
        self = notes
    }

    /// The text of HTML notes as Markdown list items: each paragraph, and
    /// each item of a list, is an item with its text as it is. The HTML
    /// reader writes an item of a list as a tab, a marker and a tab, and the
    /// marker can be any text: `•`, `◦` and `▪` for lists in lists, and a
    /// number with no period for a numbered list. It writes `<br>` as a line
    /// separator, and the lines of an item join with a space.
    private static func markdown(_ html: NSAttributedString) -> String {
        let text = html.string as NSString
        var lines: [String] = []
        text.enumerateSubstrings(
            in: NSRange(location: 0, length: text.length),
            options: .byParagraphs
        ) { paragraph, range, _, _ in
            guard let paragraph, range.length > 0 else { return }
            var item = Substring(paragraph)
            let style = html.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
            if let style = style as? NSParagraphStyle, !style.textLists.isEmpty {
                item = item.drop { $0 == "\t" }
                if let tab = item.firstIndex(of: "\t"),
                    !item[..<tab].contains(where: \.isWhitespace)
                {
                    item = item[item.index(after: tab)...]
                }
            }
            let line = item.split(whereSeparator: \.isNewline).joined(separator: " ")
            if !line.allSatisfy(\.isWhitespace) {
                lines.append("- " + line)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Notes from the page of a release's notes link: its data as text in
    /// the page's encoding, or in UTF-8 when the page names no encoding that
    /// the app knows. A byte order mark is not text. An HTML or XHTML page
    /// reads as HTML, and any other page as Markdown. A MIME type can be in
    /// any letter case. Nil when the data is not text in that encoding, or
    /// has no text.
    init?(data: Data, url: URL, textEncodingName: String?, mimeType: String?) {
        let encoding = textEncodingName.flatMap { name -> String.Encoding? in
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard encoding != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        }
        guard var text = String(data: data, encoding: encoding ?? .utf8) else { return nil }
        // Foundation drops the mark of UTF-8, and keeps the mark of UTF-16
        // whose name gives the byte order.
        if text.unicodeScalars.first == "\u{FEFF}" {
            text.unicodeScalars.removeFirst()
        }

        let type = mimeType?.lowercased() ?? ""
        let isHTML =
            type.hasPrefix("text/html") || type.hasPrefix("application/xhtml+xml")
            || ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased())
        self.init(text, format: isHTML ? "html" : "markdown")
    }
}
