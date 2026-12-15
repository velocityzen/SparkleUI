import Foundation

/// A new version of the app, as the update views show it.
public struct UpdateRelease: Equatable, Sendable {
    /// The version that users see, such as "1.2.1". It is empty when Sparkle
    /// goes on with an update that it downloaded in an earlier session.
    public var version: String
    /// When the release came out.
    public var date: Date?
    /// The size of the download, in bytes.
    public var size: UInt64?
    /// The release notes, which the details show for an update that is
    /// available.
    public var notes: ReleaseNotes?
    /// A release that the app cannot install itself. Its page tells more.
    public var isInformationOnly: Bool
    /// The page of the release, which Learn More opens for a release that
    /// the app cannot install itself.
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
    /// Sparkle installs the update, and opens the app again.
    case installing(UpdateRelease)
    /// The user checked, and the app is up to date. The message says more,
    /// such as "My App 1.2.0 is the newest version."
    case upToDate(message: String)
    /// A check or an update failed. The message says why.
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

    /// Whether the step is work that goes on with no question for the user:
    /// a check, a download, preparing, or installing.
    var isProgress: Bool {
        switch self {
            case .checking, .downloading, .preparing, .installing:
                true
            case .idle, .permission, .available, .readyToRestart, .upToDate, .failed:
                false
        }
    }

    /// Whether the user can stop the step: a check or a download.
    var canCancel: Bool {
        switch self {
            case .checking, .downloading:
                true
            case .idle, .permission, .available, .preparing, .readyToRestart, .installing,
                .upToDate, .failed:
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
    /// "Update Available: 1.2.1". It shows the percent done, as the user's
    /// locale writes a percent, when the progress is known.
    public var summary: String {
        let percent = percent?.formatted(.percent)
        switch self {
            case .idle:
                return ""
            case .permission:
                return String(
                    localized: "Check for Updates Automatically?",
                    bundle: .module,
                    comment:
                        "A pill or a menu item: the app asks whether it can check for updates on its own."
                )
            case .checking:
                return String(
                    localized: "Checking for Updates…",
                    bundle: .module,
                    comment: "A pill or a menu item while the app checks for updates."
                )
            case .available(let release, _):
                return release.version.isEmpty
                    ? String(
                        localized: "Update Available",
                        bundle: .module,
                        comment: "A pill or a menu item: an update whose version is not known."
                    )
                    : String(
                        localized: "Update Available: \(release.version)",
                        bundle: .module,
                        comment: "A pill or a menu item: an update and its version, such as 1.3.0."
                    )
            case .downloading:
                return percent.map {
                    String(
                        localized: "Downloading Update… \($0)",
                        bundle: .module,
                        comment:
                            "A pill or a menu item while an update downloads, such as: Downloading Update… 29%"
                    )
                }
                    ?? String(
                        localized: "Downloading Update…",
                        bundle: .module,
                        comment: "A pill or a menu item while an update downloads."
                    )
            case .preparing:
                return percent.map {
                    String(
                        localized: "Preparing Update… \($0)",
                        bundle: .module,
                        comment:
                            "A pill or a menu item while the app prepares an update, such as: Preparing Update… 29%"
                    )
                }
                    ?? String(
                        localized: "Preparing Update…",
                        bundle: .module,
                        comment: "A pill or a menu item while the app prepares an update."
                    )
            case .readyToRestart(let release):
                return release.version.isEmpty
                    ? String(
                        localized: "Restart to Update",
                        bundle: .module,
                        comment:
                            "A pill or a menu item: an update whose version is not known is ready."
                    )
                    : String(
                        localized: "Restart to Install \(release.version)",
                        bundle: .module,
                        comment:
                            "A pill or a menu item: an update is ready, such as: Restart to Install 1.3.0"
                    )
            case .installing:
                return String(
                    localized: "Installing Update…",
                    bundle: .module,
                    comment: "A pill or a menu item while an update installs."
                )
            case .upToDate:
                return String(
                    localized: "No Updates Available",
                    bundle: .module,
                    comment: "A pill or a menu item: the app has the newest version."
                )
            case .failed:
                return String(
                    localized: "Update Failed",
                    bundle: .module,
                    comment: "A pill or a menu item: a check or an update failed."
                )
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
