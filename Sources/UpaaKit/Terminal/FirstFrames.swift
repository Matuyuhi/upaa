import Foundation
import Metal
import QuartzCore

/// Draws the last of a new pane's first frames once more. macOS can drop the last frames when they come within a few
/// milliseconds of each other, and the screen keeps an older one until the pane draws again (#618). It does the same to a
/// small app that only fills a new CAMetalLayer, and stops once the layer has shown some frames. It showed every frame that
/// came a while after the one before.
@MainActor
final class FirstFrames {
    /// A frame is quick when it is drawn sooner than this after the GPU has finished the one before, or before that. The one
    /// more comes this long after the GPU has finished the last quick one.
    static let pause: TimeInterval = 0.05
    /// How many frames count as the first ones.
    static let count = 10

    private let drawAgain: () -> Void
    private var timer: Timer?
    /// When the GPU finished the last frame, in seconds.
    private var last: TimeInterval?
    private var drawn = 0, unfinished = 0
    private var areOver = false

    init(drawAgain: @escaping () -> Void) {
        self.drawAgain = drawAgain
    }

    /// Call before the frame's commandBuffer is committed.
    func follow(_ commandBuffer: MTLCommandBuffer) {
        guard !areOver else { return }
        timer?.invalidate()
        let isQuick = draws(at: CACurrentMediaTime())
        commandBuffer.addCompletedHandler { [weak self] _ in
            // Not on the main thread, which may be busy for longer than the pause.
            let time = CACurrentMediaTime()
            DispatchQueue.main.async {
                self?.finished(at: time)
                if isQuick { self?.drawOnceMore() }
            }
        }
    }

    private func drawOnceMore() {
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.pause, repeats: false) { [drawAgain] _ in drawAgain() }
        // Also under an alert, where a new pane may print nothing more (#763).
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// A frame is drawn at time. Returns whether it is quick, so that it has to be drawn once more if no other comes.
    func draws(at time: TimeInterval) -> Bool {
        let isQuick = unfinished > 0 || last.map { time - $0 < Self.pause } ?? true
        unfinished += 1
        drawn += 1
        // Not while quick ones still come, or their last would be left as it is.
        if drawn >= Self.count, !isQuick { areOver = true }
        return isQuick && !areOver
    }

    /// The GPU finished a frame at time.
    func finished(at time: TimeInterval) {
        unfinished -= 1
        last = time
    }
}
