import Foundation

/// The steps of an update, as `UpdateDriver` gets them from Sparkle. The
/// tests and the simulator call them too.
extension Updates {
    func askPermission(reply: @escaping (Bool) -> Void) {
        move(to: .permission, pending: .permission(reply))
    }

    func startChecking(cancel: @escaping () -> Void) {
        userAsked = true
        move(to: .checking, pending: .cancel(cancel))
    }

    func found(
        _ release: UpdateRelease,
        isDownloaded: Bool,
        userInitiated: Bool,
        reply: @escaping (UpdateChoice) -> Void
    ) {
        if userInitiated {
            userAsked = true
        }
        userChoseInstall = false
        move(to: .available(release, isDownloaded: isDownloaded), pending: .choice(reply))
    }

    /// Release notes that Sparkle downloaded from the release's notes link.
    func notesArrived(_ notes: ReleaseNotes) {
        guard case .available(var release, let isDownloaded) = state else { return }
        release.notes = notes
        self.release = release
        state = .available(release, isDownloaded: isDownloaded)
    }

    func notFound(message: String, acknowledgement: @escaping () -> Void) {
        move(to: .upToDate(message: message), pending: .acknowledgement(acknowledgement))
    }

    func failed(message: String, acknowledgement: @escaping () -> Void) {
        move(to: .failed(message: message), pending: .acknowledgement(acknowledgement))
    }

    func downloadStarted(cancel: @escaping () -> Void) {
        move(to: .downloading(knownRelease, received: 0, expected: nil), pending: .cancel(cancel))
    }

    func downloadExpected(_ length: UInt64) {
        guard case .downloading(let release, let received, _) = state else { return }
        state = .downloading(release, received: received, expected: length)
    }

    func downloadReceived(_ length: UInt64) {
        guard case .downloading(let release, let received, let expected) = state else { return }
        let (sum, overflow) = received.addingReportingOverflow(length)
        state = .downloading(release, received: overflow ? .max : sum, expected: expected)
    }

    func preparingStarted() {
        move(to: .preparing(knownRelease, progress: nil), pending: nil)
    }

    /// Progress that is not a number keeps the progress that is known.
    func preparingProgress(_ progress: Double) {
        guard case .preparing(let release, let known) = state else { return }
        state = .preparing(release, progress: progress.isNaN ? known : min(max(progress, 0), 1))
    }

    /// The update is ready. If the user chose to install it, the app restarts
    /// into it now. Otherwise, it waits for the user.
    func readyToInstall(reply: @escaping (UpdateChoice) -> Void) {
        if userChoseInstall {
            answer(.installing(knownRelease)) { reply(.install) }
        } else {
            move(to: .readyToRestart(knownRelease), pending: .choice(reply))
        }
    }

    /// Sparkle installs the update. If the app did not quit for it, the user
    /// can restart it.
    func installing(applicationTerminated: Bool, retry: @escaping () -> Void) {
        if applicationTerminated {
            move(to: .installing(knownRelease), pending: nil)
        } else {
            move(to: .readyToRestart(knownRelease), pending: .restart(retry))
        }
    }

    /// Sparkle downloaded an update on its own, and installs it when the app
    /// quits. `restart` installs it now, and opens the app again.
    func installsOnQuit(_ release: UpdateRelease, restart: @escaping () -> Void) {
        move(to: .readyToRestart(release), pending: .restart(restart))
    }

    func installed(acknowledgement: @escaping () -> Void) {
        answer(.idle, acknowledgement)
    }

    /// Sparkle ended the update session.
    func dismissed() {
        move(to: .idle, pending: nil)
    }
}
