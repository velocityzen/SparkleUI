import Foundation
import Sparkle

extension Updates {
    /// Keeps the settings and the menu as the updater has them.
    func observe(_ updater: SPUUpdater) {
        func mirror<Value: Sendable>(
            _ keyPath: KeyPath<SPUUpdater, Value>,
            into set: @escaping @MainActor @Sendable (Updates, Value) -> Void
        ) -> NSKeyValueObservation {
            updater.observe(keyPath, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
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
            mirror(\.updateCheckInterval) { $0.checkInterval = $1 },
        ]
    }
}
