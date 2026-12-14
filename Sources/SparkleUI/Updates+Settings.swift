import Foundation
import Sparkle

extension Updates {
    /// Keeps the settings and the menu as the updater has them.
    func observe(_ updater: SPUUpdater) {
        func mirror(
            _ keyPath: KeyPath<SPUUpdater, Bool>,
            into set: @escaping @MainActor @Sendable (Updates, Bool) -> Void
        ) -> NSKeyValueObservation {
            updater.observe(keyPath, options: [.initial, .new]) { [weak self] _, change in
                let value = change.newValue ?? false
                Task { @MainActor in
                    if let self {
                        set(self, value)
                    }
                }
            }
        }
        observations = [
            mirror(\.canCheckForUpdates) { $0.canCheckForUpdates = $1 },
            mirror(\.automaticallyChecksForUpdates) { $0.automaticallyChecks = $1 },
            mirror(\.automaticallyDownloadsUpdates) { $0.automaticallyDownloads = $1 },
            mirror(\.allowsAutomaticUpdates) { $0.allowsAutomaticDownloads = $1 },
        ]
    }
}
