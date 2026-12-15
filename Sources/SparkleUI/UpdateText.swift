import Foundation

/// The words of the details for each step, which `UpdateDetailsView` shows.
/// They come from the package's String Catalog, in the language of the app.
extension Updates {
    /// The title of the details for the step, such as "My App 1.3.0 is
    /// available".
    var detailsTitle: String {
        switch state {
            case .idle:
                return appName
            case .permission:
                return String(
                    localized: "Check for updates automatically?",
                    bundle: .module,
                    comment:
                        "The title of the question whether the app can check for updates on its own."
                )
            case .checking:
                return String(
                    localized: "Checking for updates…",
                    bundle: .module,
                    comment: "The title of the details while the app checks for updates."
                )
            case .available(let release, _):
                guard let name = name(release) else {
                    return String(
                        localized: "An update is available",
                        bundle: .module,
                        comment: "The title of an update whose version is not known."
                    )
                }
                return String(
                    localized: "\(name) is available",
                    bundle: .module,
                    comment:
                        "The title of an update, such as: My App 1.3.0 is available"
                )
            case .downloading(let release, _, _):
                guard let name = name(release) else {
                    return String(
                        localized: "Downloading the update…",
                        bundle: .module,
                        comment:
                            "The title of the details while an update whose version is not known downloads."
                    )
                }
                return String(
                    localized: "Downloading \(name)…",
                    bundle: .module,
                    comment:
                        "The title while an update downloads, such as: Downloading My App 1.3.0…"
                )
            case .preparing(let release, _):
                guard let name = name(release) else {
                    return String(
                        localized: "Preparing the update…",
                        bundle: .module,
                        comment:
                            "The title while the app prepares an update whose version is not known."
                    )
                }
                return String(
                    localized: "Preparing \(name)…",
                    bundle: .module,
                    comment:
                        "The title while the app prepares an update, such as: Preparing My App 1.3.0…"
                )
            case .readyToRestart(let release):
                guard let name = name(release) else {
                    return String(
                        localized: "The update is ready",
                        bundle: .module,
                        comment:
                            "The title of an update whose version is not known, when it is ready to install."
                    )
                }
                return String(
                    localized: "\(name) is ready",
                    bundle: .module,
                    comment:
                        "The title of an update that is ready, such as: My App 1.3.0 is ready"
                )
            case .installing(let release):
                guard let name = name(release) else {
                    return String(
                        localized: "Installing the update…",
                        bundle: .module,
                        comment:
                            "The title of the details while an update whose version is not known installs."
                    )
                }
                return String(
                    localized: "Installing \(name)…",
                    bundle: .module,
                    comment:
                        "The title while an update installs, such as: Installing My App 1.3.0…"
                )
            case .upToDate:
                return String(
                    localized: "\(appName) is up to date",
                    bundle: .module,
                    comment:
                        "The title when the app has the newest version, such as: My App is up to date"
                )
            case .failed:
                return String(
                    localized: "The update did not work",
                    bundle: .module,
                    comment: "The title of the details when a check or an update fails."
                )
        }
    }

    /// The line under the title of the details, such as "You have 1.2.0 ·
    /// Released Dec 1, 2026 · 2.8 MB", or nil for a step with no line.
    var detailsSubtitle: String? {
        switch state {
            case .permission:
                return String(
                    localized:
                        """
                        \(appName) can look for a new version \(Self.checkFrequency(checkInterval)). \
                        It shows a new version, and opens no windows.
                        """,
                    bundle: .module,
                    comment:
                        "Asks whether the app can check on its own. Values: the app's name, how often (every day)"
                )
            case .available(let release, _):
                let parts = [
                    currentVersion.isEmpty
                        ? nil
                        : String(
                            localized: "You have \(currentVersion)",
                            bundle: .module,
                            comment:
                                "The version of the app that runs, under the title of an update."
                        ),
                    release.date.map { date in
                        String(
                            localized:
                                "Released \(date.formatted(date: .abbreviated, time: .omitted))",
                            bundle: .module,
                            comment: "The date of an update, under its title."
                        )
                    },
                    release.size.map(UpdateState.bytes),
                ]
                .compactMap { $0 }
                return parts.isEmpty ? nil : parts.joined(separator: " · ")
            case .readyToRestart:
                return String(
                    localized:
                        "It installs when \(appName) quits. Restart \(appName) to install it now.",
                    bundle: .module,
                    comment:
                        "Under the title of an update that is ready. Both values are the app's name."
                )
            case .upToDate(let message), .failed(let message):
                return message
            case .idle, .checking, .downloading, .preparing, .installing:
                return nil
        }
    }

    /// "My App 1.3.0", or nil when the version is not known.
    private func name(_ release: UpdateRelease) -> String? {
        release.version.isEmpty ? nil : "\(appName) \(release.version)"
    }

    /// How often Sparkle checks, such as "every day" or "every 2 weeks": in
    /// weeks, days, hours or minutes, the largest unit that measures the
    /// interval with nothing left over. The interval rounds to whole
    /// minutes, from 1 minute to 2^31 − 1 minutes. An interval that is not
    /// a number reads as a day, Sparkle's default.
    static func checkFrequency(_ interval: TimeInterval) -> String {
        let minutes =
            interval.isNaN
            ? 1440 : Int(min(max((interval / 60).rounded(), 1), Double(Int32.max)))
        let (count, unit): (Int, FrequencyUnit) =
            if minutes.isMultiple(of: 10_080) {
                (minutes / 10_080, .week)
            } else if minutes.isMultiple(of: 1440) {
                (minutes / 1440, .day)
            } else if minutes.isMultiple(of: 60) {
                (minutes / 60, .hour)
            } else {
                (minutes, .minute)
            }
        // A count of 1 has a string of its own, with no number. SwiftPM's
        // native build system copies the String Catalog without compiling
        // it. Each string is then its key, with no plural forms.
        return count == 1 ? once(unit) : every(count, unit)
    }

    private enum FrequencyUnit {
        case week, day, hour, minute
    }

    /// "every week", "every day", "every hour" or "every minute".
    private static func once(_ unit: FrequencyUnit) -> String {
        switch unit {
            case .week:
                String(
                    localized: "every week",
                    bundle: .module,
                    comment: "How often the app checks for updates: once a week."
                )
            case .day:
                String(
                    localized: "every day",
                    bundle: .module,
                    comment: "How often the app checks for updates: once a day."
                )
            case .hour:
                String(
                    localized: "every hour",
                    bundle: .module,
                    comment: "How often the app checks for updates: once an hour."
                )
            case .minute:
                String(
                    localized: "every minute",
                    bundle: .module,
                    comment: "How often the app checks for updates: once a minute."
                )
        }
    }

    /// "every 2 weeks", "every 3 days" and so on, for a count of 2 or more.
    private static func every(_ count: Int, _ unit: FrequencyUnit) -> String {
        switch unit {
            case .week:
                String(
                    localized: "every \(count) weeks",
                    bundle: .module,
                    comment:
                        "How often the app checks for updates, in weeks. The number is 2 or more."
                )
            case .day:
                String(
                    localized: "every \(count) days",
                    bundle: .module,
                    comment:
                        "How often the app checks for updates, in days. The number is 2 or more."
                )
            case .hour:
                String(
                    localized: "every \(count) hours",
                    bundle: .module,
                    comment:
                        "How often the app checks for updates, in hours. The number is 2 or more."
                )
            case .minute:
                String(
                    localized: "every \(count) minutes",
                    bundle: .module,
                    comment:
                        "How often the app checks for updates, in minutes. The number is 2 or more."
                )
        }
    }
}

extension UpdateState {
    /// How much of the download arrived, such as "1.2 MB of 2.8 MB", or
    /// only what arrived while the size is not known. It shows no more than
    /// the size. Nil for a step that does not download.
    var downloadedText: String? {
        guard case .downloading(_, let received, let expected) = self else { return nil }
        guard let expected, expected > 0 else { return Self.bytes(received) }
        return String(
            localized: "\(Self.bytes(min(received, expected))) of \(Self.bytes(expected))",
            bundle: .module,
            comment: "The progress of a download, such as 1.2 MB of 2.8 MB."
        )
    }

    /// A count of bytes as Finder shows the size of a file, such as "2.8 MB".
    static func bytes(_ count: UInt64) -> String {
        Int64(clamping: count).formatted(.byteCount(style: .file))
    }
}
