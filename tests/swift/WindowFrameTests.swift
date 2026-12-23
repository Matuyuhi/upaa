import AppKit
import XCTest
@testable import UpaaKit

/// Where a window goes whose place was kept with other screens.
final class WindowFrameTests: XCTestCase {
    /// The main screen has a menu bar at its top; the other is to its right.
    private let main: WindowFrame.Screen = (NSRect(x: 0, y: 0, width: 1000, height: 800),
                                            NSRect(x: 0, y: 0, width: 1000, height: 770))
    private let right: WindowFrame.Screen = (NSRect(x: 1000, y: 0, width: 500, height: 500),
                                             NSRect(x: 1000, y: 0, width: 500, height: 500))

    private func fitted(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        WindowFrame.fitted(NSRect(x: x, y: y, width: width, height: height), to: [main, right], main: main)
    }

    func testAWindowWhollyOnAScreenStays() {
        for (x, y) in [(100, 100), (0, 0), (700, 570), (1200, 300)] as [(CGFloat, CGFloat)] {
            XCTAssertEqual(fitted(x, y, 300, 200), NSRect(x: x, y: y, width: 300, height: 200))
        }
    }

    func testOnePartlyOffTheScreenMovesOntoTheOneItIsMostlyOn() {
        XCTAssertEqual(fitted(-50, 100, 300, 200), NSRect(x: 0, y: 100, width: 300, height: 200))
        XCTAssertEqual(fitted(800, 700, 300, 200), NSRect(x: 700, y: 570, width: 300, height: 200), "under the menu bar")
        XCTAssertEqual(fitted(900, 100, 300, 200), NSRect(x: 1000, y: 100, width: 300, height: 200), "on both")
    }

    func testOneThatIsTooLargeGetsTheScreensSize() {
        XCTAssertEqual(fitted(-100, -100, 1050, 2000), main.free)
    }

    func testOneOnNoScreenMovesOntoTheMainOne() {
        XCTAssertEqual(fitted(5000, 5000, 300, 200), NSRect(x: 700, y: 570, width: 300, height: 200))
        let frame = NSRect(x: 5000, y: 5000, width: 300, height: 200)
        XCTAssertEqual(WindowFrame.fitted(frame, to: [], main: nil), frame, "a Mac without a screen")
    }
}
