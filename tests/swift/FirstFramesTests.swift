import Metal
import XCTest
@testable import UpaaKit

@MainActor
final class FirstFramesTests: XCTestCase {
    private let frames = FirstFrames {}

    /// Draws a frame at time, which the GPU finishes a millisecond later. Returns whether it has to be drawn once more.
    private func draw(at time: TimeInterval) -> Bool {
        defer { frames.finished(at: time + 0.001) }
        return frames.draws(at: time)
    }

    func testTheLastOfANewPanesQuickFramesIsDrawnOnceMore() { // #618
        XCTAssertTrue(draw(at: 1), "the first")
        XCTAssertFalse(draw(at: 1.1), "the one more")
        XCTAssertFalse(draw(at: 2), "one alone")
        XCTAssertTrue(draw(at: 2.002))
        XCTAssertTrue(draw(at: 2.003 + FirstFrames.pause - 0.001))
        XCTAssertFalse(draw(at: 3), "the one more")
    }

    /// macOS gets both at about the same time.
    func testAFrameDrawnBeforeTheGPUFinishedTheOneBeforeIsQuick() { // #618
        XCTAssertTrue(frames.draws(at: 1))
        XCTAssertTrue(frames.draws(at: 2), "the GPU was held up")
        frames.finished(at: 3)
        frames.finished(at: 3.001)
        XCTAssertFalse(draw(at: 4))
    }

    /// Then a pane in use draws nothing twice.
    func testQuickFramesAreNotDrawnOnceMoreAfterTheFirstOnes() { // #618
        for frame in 1...FirstFrames.count { XCTAssertTrue(draw(at: Double(frame) / 100)) }
        XCTAssertTrue(draw(at: 0.11), "still in the same row of quick ones")
        XCTAssertFalse(draw(at: 1), "the one more")
        XCTAssertFalse(draw(at: 1.002))
    }

    /// A pane that opens under an alert may print nothing more, and would keep an older frame until the alert is answered.
    func testTheOneMoreAlsoComesUnderAnAlert() throws { // #763
        var drawnOnceMore = 0
        let frames = FirstFrames { drawnOnceMore += 1 }
        let frame = try XCTUnwrap(MTLCreateSystemDefaultDevice()?.makeCommandQueue()?.makeCommandBuffer())
        frames.follow(frame)
        frame.commit()
        withExtendedLifetime(frames) { waitUnderAnAlert { drawnOnceMore > 0 } }
        XCTAssertEqual(drawnOnceMore, 1)
    }
}
