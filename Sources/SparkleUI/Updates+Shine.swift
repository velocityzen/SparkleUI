import Foundation

/// The shine of the menu bar icon, for `Presentation.menuBar`.
extension Updates {
    /// Shines the icon while an update or a question waits for the user,
    /// with sweeps of light unless the user asks for less motion.
    func updateShine() {
        let shines = presentation == .menuBar && state.needsAttention
        guard shines != isShining else { return }
        isShining = shines
        sweeps?.cancel()
        sweeps = nil
        if shineSweep != nil {
            shineSweep = nil
        }
        if shines, !reducesMotion() {
            startSweeps()
        }
    }

    /// Sweeps light over the menu bar icon three times. The icon keeps its
    /// color after that, while the update waits.
    private func startSweeps() {
        // The task checks for cancellation before each change of the sweep:
        // `updateShine` can cancel it before it first runs.
        sweeps = Task { [weak self] in
            let frames = 36
            for _ in 0..<3 {
                for frame in 0...frames {
                    guard !Task.isCancelled else { return }
                    self?.shineSweep = Double(frame) / Double(frames)
                    try? await Task.sleep(for: .milliseconds(30))
                }
                guard !Task.isCancelled else { return }
                self?.shineSweep = nil
                try? await Task.sleep(for: .milliseconds(600))
            }
        }
    }
}
