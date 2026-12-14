import Foundation
import SwiftUI
import os

extension UpdateRelease {
    /// A release with notes, for previews and the simulator.
    public static let sample = UpdateRelease(
        version: "1.3.0",
        date: Date(timeIntervalSince1970: 1_797_275_000),
        size: 2_812_662,
        notes: ReleaseNotes(
            markdown: """
                # What is new since 1.2.0

                ## ✨ New features

                - The app updates quietly: a new version shows in the menu bar, and no window opens
                - The update window shows what is new, as sections of release notes

                ## 🔧 Improvements

                - Check for Updates… shows the progress of the download
                - Release notes keep their `code` and [links](https://sparkle-project.org)

                ## 🐛 Fixes

                - After you allow the app in Privacy & Security → Accessibility, its menu turns on
                - The version in Finder is the version of the release
                """
        )
    )
}

#if DEBUG
    /// Steps of updates that the simulator plays without Sparkle, to try the
    /// views in the app. Start the app with `-SparkleUISimulate <scenario>`,
    /// such as `-SparkleUISimulate scheduled`. Then Check for Updates… plays
    /// `userCheck`.
    public enum UpdateScenario: String, CaseIterable, Sendable {
        /// A scheduled check finds an update, and the user installs it.
        case scheduled
        /// Sparkle downloaded an update on its own, and it is ready.
        case readyOnQuit
        /// Sparkle asks whether it can check on its own.
        case permission
        /// The user checks, and installs the update found.
        case userCheck
        /// The user checks, and the app is up to date.
        case upToDate
        /// The user checks, and the check fails.
        case failure
    }

    extension Updates {
        private static let simulatorLog = Logger(subsystem: "SparkleUI", category: "Simulator")

        /// Plays `scenario` when the app starts, and `userCheck` for each
        /// Check for Updates….
        func startSimulation(_ scenario: UpdateScenario?) {
            canCheckForUpdates = true
            automaticallyChecks = true
            allowsAutomaticDownloads = true
            startCheck = { [weak self] in self?.simulate(.userCheck) }
            if let scenario {
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    simulate(scenario)
                }
            }
        }

        /// Plays `scenario`, as Sparkle would call `Updates`.
        public func simulate(_ scenario: UpdateScenario) {
            let log = Self.simulatorLog
            switch scenario {
                case .scheduled:
                    found(.sample, isDownloaded: false, userInitiated: false) {
                        [weak self] choice in
                        log.info("Chose \(String(describing: choice), privacy: .public)")
                        if choice == .install {
                            self?.simulateDownload()
                        }
                    }
                case .readyOnQuit:
                    installsOnQuit(.sample) { [weak self] in
                        log.info("Restart into the update")
                        self?.simulateRelaunch()
                    }
                case .permission:
                    askPermission { allowed in log.info("Automatic checks: \(allowed)") }
                case .userCheck, .upToDate, .failure:
                    simulateCheck(scenario)
            }
        }

        private func simulateCheck(_ scenario: UpdateScenario) {
            let check = Task { [weak self] in
                try await Task.sleep(for: .seconds(1.5))
                guard let self else { return }
                switch scenario {
                    case .upToDate:
                        notFound(message: "\(appName) \(currentVersion) is the newest version.") {}
                    case .failure:
                        failed(
                            message:
                                "The update feed could not be loaded. The network connection was lost."
                        ) {}
                    default:
                        found(.sample, isDownloaded: false, userInitiated: true) {
                            [weak self] choice in
                            if choice == .install {
                                self?.simulateDownload()
                            }
                        }
                }
            }
            startChecking { check.cancel() }
        }

        private func simulateDownload() {
            let download = Task { [weak self] in
                let size = UpdateRelease.sample.size ?? 1
                try await Task.sleep(for: .milliseconds(300))
                self?.downloadExpected(size)
                for _ in 0..<40 {
                    try await Task.sleep(for: .milliseconds(100))
                    self?.downloadReceived(size / 40 + 1)
                }
                self?.preparingStarted()
                for step in 1...10 {
                    try await Task.sleep(for: .milliseconds(100))
                    self?.preparingProgress(Double(step) / 10)
                }
                self?.readyToInstall { [weak self] choice in
                    if choice == .install {
                        self?.simulateRelaunch()
                    }
                }
            }
            downloadStarted { download.cancel() }
        }

        /// Pretends that the app restarted into the update.
        private func simulateRelaunch() {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.dismissed()
            }
        }
    }
#endif

// MARK: - Previews

extension Updates {
    /// Updates at `state`, with no Sparkle in them, for previews.
    public static func preview(
        _ state: UpdateState,
        presentation: Presentation = .window,
        appName: String = "Wool",
        currentVersion: String = "1.2.0"
    ) -> Updates {
        let updates = Updates(
            presentation: presentation,
            appName: appName,
            currentVersion: currentVersion
        )
        updates.canCheckForUpdates = true
        updates.automaticallyChecks = true
        updates.allowsAutomaticDownloads = true
        updates.state = state
        updates.release = state.release
        updates.pending = .preview
        updates.refresh()
        return updates
    }

    /// A preview's answer: the next step, so the buttons do something.
    func previewPerform(_ action: UpdateAction) {
        switch (action, state) {
            case (.install, .available(let release, _)):
                state = .downloading(release, received: 0, expected: release.size)
            case (.install, _), (.cancel, _), (.later, _), (.skip, _), (.dismiss, _),
                (.learnMore, _),
                (.allowAutomaticChecks, _), (.denyAutomaticChecks, _):
                state = .idle
        }
        refresh()
    }
}

#Preview("Available") {
    UpdateDetailsView(updates: .preview(.available(.sample, isDownloaded: false)))
}

#Preview("Available, downloaded") {
    UpdateDetailsView(updates: .preview(.available(.sample, isDownloaded: true)))
}

#Preview("Available, no notes") {
    var release = UpdateRelease.sample
    release.notes = nil
    return UpdateDetailsView(updates: .preview(.available(release, isDownloaded: false)))
}

#Preview("Information only") {
    var release = UpdateRelease.sample
    release.isInformationOnly = true
    return UpdateDetailsView(updates: .preview(.available(release, isDownloaded: false)))
}

#Preview("Permission") {
    UpdateDetailsView(updates: .preview(.permission))
}

#Preview("Checking") {
    UpdateDetailsView(updates: .preview(.checking))
}

#Preview("Downloading") {
    UpdateDetailsView(
        updates: .preview(.downloading(.sample, received: 1_204_224, expected: 2_812_662))
    )
}

#Preview("Preparing") {
    UpdateDetailsView(updates: .preview(.preparing(.sample, progress: 0.4)))
}

#Preview("Ready to restart") {
    UpdateDetailsView(updates: .preview(.readyToRestart(.sample)))
}

#Preview("Installing") {
    UpdateDetailsView(updates: .preview(.installing(.sample)))
}

#Preview("Up to date") {
    UpdateDetailsView(updates: .preview(.upToDate(message: "Wool 1.2.0 is the newest version.")))
}

#Preview("Failed") {
    UpdateDetailsView(
        updates: .preview(
            .failed(
                message: "The update feed could not be loaded. The network connection was lost."
            )
        )
    )
}

#Preview("Pills") {
    VStack(alignment: .trailing, spacing: 10) {
        UpdatePill(updates: .preview(.available(.sample, isDownloaded: false)))
        UpdatePill(
            updates: .preview(.downloading(.sample, received: 1_204_224, expected: 2_812_662))
        )
        UpdatePill(updates: .preview(.readyToRestart(.sample)))
        UpdatePill(updates: .preview(.checking))
        UpdatePill(updates: .preview(.failed(message: "")))
    }
    .padding()
}

#Preview("Menu bar icon") {
    let icon = NSImage(systemSymbolName: "drop.fill", accessibilityDescription: nil) ?? NSImage()
    let shining = Updates.preview(.available(.sample, isDownloaded: false), presentation: .menuBar)
    HStack(spacing: 16) {
        Updates.preview(.idle, presentation: .menuBar).menuBarIcon(icon)
        shining.menuBarIcon(icon)
        Image(nsImage: MenuBarShine.image(icon, sweep: 0.5))
    }
    .font(.largeTitle)
    .padding()
}
