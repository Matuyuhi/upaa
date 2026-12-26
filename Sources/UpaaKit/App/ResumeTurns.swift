import Foundation

/// When the Claude Codes of the tabs from last time start: one at a time, over all windows (#382, #436).
final class ResumeTurns {
    /// Between two of them.
    private let gap: TimeInterval
    /// Starts the next one that waits, which calls started; does nothing with none.
    private let startNext: () -> Void
    private var timer: Timer?

    init(gap: TimeInterval, startNext: @escaping () -> Void) {
        self.gap = gap
        self.startNext = startNext
    }

    /// More wait now: the first starts at once, unless one started less than gap ago.
    func begin() {
        if timer?.isValid != true { startNext() }
    }

    /// One started, at its turn or picked before it: the next one's turn is gap from now.
    func started() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: gap, repeats: false) { [weak self] _ in self?.startNext() }
    }
}
