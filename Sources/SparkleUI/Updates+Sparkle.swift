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

    /// Sparkle found `release`, with `notes` from its appcast item, which
    /// show in place of the release's own notes.
    func found(
        _ release: UpdateRelease,
        notes: UnreadNotes? = nil,
        isDownloaded: Bool,
        userInitiated: Bool,
        reply: @escaping (UpdateChoice) -> Void
    ) {
        if userInitiated {
            userAsked = true
        }
        userChoseInstall = false
        unreadNotes = notes
        move(to: .available(release, isDownloaded: isDownloaded), pending: .choice(reply))
    }

    /// Release notes that Sparkle downloaded from the release's notes link.
    func notesArrived(_ notes: UnreadNotes) {
        guard case .available = state else { return }
        unreadNotes = notes
        refresh()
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

    /// Gives the release that is available its notes that arrived: notes in
    /// HTML only with `includingHTML`. Notes for a step that is not
    /// available are dropped.
    func readUnreadNotes(includingHTML: Bool) {
        guard let notes = unreadNotes else { return }
        guard case .available(var release, let isDownloaded) = state else {
            unreadNotes = nil
            return
        }
        guard includingHTML || !notes.isHTML else { return }
        unreadNotes = nil
        guard let read = readNotes(notes) else { return }
        release.notes = read
        self.release = release
        state = .available(release, isDownloaded: isDownloaded)
    }
}
