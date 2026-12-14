import Foundation

/// A new version of the app, as the update views show it.
public struct UpdateRelease: Equatable, Sendable {
    /// The version that users see, such as "1.2.1". It is empty when Sparkle
    /// goes on with an update that it downloaded in an earlier session.
    public var version: String
    public var date: Date?
    /// The size of the download, in bytes.
    public var size: UInt64?
    public var notes: ReleaseNotes?
    /// A release that the app cannot install itself. Its page tells more.
    public var isInformationOnly: Bool
    public var infoURL: URL?

    public init(
        version: String,
        date: Date? = nil,
        size: UInt64? = nil,
        notes: ReleaseNotes? = nil,
        isInformationOnly: Bool = false,
        infoURL: URL? = nil
    ) {
        self.version = version
        self.date = date
        self.size = size
        self.notes = notes
        self.isInformationOnly = isInformationOnly
        self.infoURL = infoURL
    }
}

/// The step of an update that the app is at.
public enum UpdateState: Equatable, Sendable {
    /// No update goes on.
    case idle
    /// Sparkle asks whether the app can check for updates on its own.
    case permission
    /// The user checks for updates.
    case checking
    /// A new version is out. When `isDownloaded` is true, the app downloaded
    /// it already, and an install starts at once.
    case available(UpdateRelease, isDownloaded: Bool)
    /// `expected` is nil until the server sends the size.
    case downloading(UpdateRelease, received: UInt64, expected: UInt64?)
    /// `progress` goes from 0 to 1, and is nil until it is known.
    case preparing(UpdateRelease, progress: Double?)
    /// The update is ready. It installs when the app quits, or when the user
    /// restarts the app for it.
    case readyToRestart(UpdateRelease)
    case installing(UpdateRelease)
    /// The user checked, and the app is up to date.
    case upToDate(message: String)
    case failed(message: String)

    /// The release of this step, if it has one.
    public var release: UpdateRelease? {
        switch self {
            case .available(let release, _), .downloading(let release, _, _),
                .preparing(let release, _), .readyToRestart(let release), .installing(let release):
                release
            case .idle, .permission, .checking, .upToDate, .failed:
                nil
        }
    }

    /// Whether an update or a question waits for the user. The menu bar icon
    /// shines while one does.
    public var needsAttention: Bool {
        switch self {
            case .permission, .available, .readyToRestart:
                true
            case .idle, .checking, .downloading, .preparing, .installing, .upToDate, .failed:
                false
        }
    }

    /// The progress of a download or of preparing, from 0 to 1, when it is
    /// known.
    public var progress: Double? {
        switch self {
            case .downloading(_, let received, let expected?) where expected > 0:
                min(Double(received) / Double(expected), 1)
            case .preparing(_, let progress?) where !progress.isNaN:
                min(max(progress, 0), 1)
            default:
                nil
        }
    }

    /// The progress in whole percent, rounded down, when it is known: 29
    /// of 100 bytes is 29%. A Double does not give that, because
    /// 29.0 / 100 * 100 is 28.999….
    var percent: Int? {
        switch self {
            case .downloading(_, let received, let expected?) where expected > 0:
                let share = min(received, expected).multipliedFullWidth(by: 100)
                return Int(expected.dividingFullWidth(share).quotient)
            default:
                // Within a billionth of a percent, as a decimal reads.
                return progress.map { Int(($0 * 100 + 1e-9).rounded(.down)) }
        }
    }

    /// A short line for the step, for a pill or a menu item, such as
    /// "Update Available: 1.2.1".
    public var summary: String {
        let percent = percent.map { " \($0)%" } ?? ""
        switch self {
            case .idle:
                return ""
            case .permission:
                return "Check for Updates Automatically?"
            case .checking:
                return "Checking for Updates…"
            case .available(let release, _):
                return release.version.isEmpty
                    ? "Update Available" : "Update Available: \(release.version)"
            case .downloading:
                return "Downloading Update…" + percent
            case .preparing:
                return "Preparing Update…" + percent
            case .readyToRestart(let release):
                return release.version.isEmpty
                    ? "Restart to Update" : "Restart to Install \(release.version)"
            case .installing:
                return "Installing Update…"
            case .upToDate:
                return "No Updates Available"
            case .failed:
                return "Update Failed"
        }
    }

    /// The SF Symbol for the step.
    public var symbol: String {
        switch self {
            case .idle, .available: "sparkles"
            case .permission: "questionmark.circle"
            case .checking: "arrow.triangle.2.circlepath"
            case .downloading: "arrow.down.circle"
            case .preparing: "shippingbox"
            case .readyToRestart, .installing: "arrow.clockwise.circle"
            case .upToDate: "checkmark.circle"
            case .failed: "exclamationmark.triangle"
        }
    }
}

/// The user's answers to the steps of an update.
public enum UpdateAction: Hashable, Sendable, CaseIterable {
    case allowAutomaticChecks
    case denyAutomaticChecks
    /// Install a release that is available, or restart into one that is
    /// ready.
    case install
    /// Not now. An update that is ready still installs when the app quits.
    case later
    /// Do not offer this version again, unless the user checks.
    case skip
    /// Open the page of a release that the app cannot install itself, and
    /// close the update.
    case learnMore
    /// Stop a check or a download.
    case cancel
    /// Close a message: up to date, or failed.
    case dismiss
}
