import MetalKit
import XCTest
@testable import UpaaKit

final class SpareDrawablesTests: XCTestCase {
    private final class CountingView: MTKView {
        var frames = 0
        override func draw() { frames += 1 }
    }

    private let size = CGSize(width: 120, height: 80)

    private func makeView() throws -> MTKView {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let view = MTKView(frame: .zero, device: device)
        view.autoResizeDrawable = false
        view.drawableSize = size
        return view
    }

    /// The grid is fitted to the view's size, so resting must not look like a resize.
    func testAPaneThatRestsKeepsItsOwnSize() throws {
        let view = try makeView()
        let spare = SpareDrawables(of: view)
        spare.giveUp()
        XCTAssertEqual(view.drawableSize, size)
        XCTAssertEqual((view.layer as? CAMetalLayer)?.drawableSize, SpareDrawables.restSize)
    }

    /// A frame drawn at the resting size would be one color stretched over the pane.
    func testTheFrameAfterARestIsDrawnAtFullSize() throws {
        let view = try makeView()
        let spare = SpareDrawables(of: view)
        spare.giveUp()
        spare.takeBack()
        XCTAssertEqual((view.layer as? CAMetalLayer)?.drawableSize, size)
        XCTAssertEqual(view.currentDrawable?.texture.width, Int(size.width))
    }

    func testAResizeDuringARestIsKept() throws {
        let view = try makeView()
        let spare = SpareDrawables(of: view)
        spare.giveUp()
        let wider = CGSize(width: 200, height: 80)
        view.drawableSize = wider
        spare.takeBack()
        XCTAssertEqual((view.layer as? CAMetalLayer)?.drawableSize, wider)
    }

    /// The first key after the pane gets the keyboard would otherwise wait for a drawable to be made.
    func testAPaneThatGetsTheKeyboardMakesItsSparesOnce() {
        let view = CountingView(frame: .zero, device: nil)
        // As in TerminalView, or it draws on its own for each refresh of the display.
        view.isPaused = true
        let spare = SpareDrawables(of: view)
        spare.giveUp()
        spare.drew()
        spare.typing = true
        for _ in 0..<2 {
            spare.drew()
            let turn = expectation(description: "the main queue ran what was waiting")
            DispatchQueue.main.async { turn.fulfill() }
            wait(for: [turn], timeout: 5)
            XCTAssertEqual(view.frames, 1)
        }
    }
}
