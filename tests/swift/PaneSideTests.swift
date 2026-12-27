import XCTest
@testable import UpaaKit

/// Where a pane is beside another one.
final class PaneSideTests: XCTestCase {
    func testAPaneIsOnTheSideThatTheSplitPutItOn() {
        let pane = NSRect(x: 100, y: 100, width: 100, height: 100)
        let others: [(NSRect, PaneSide)] = [
            (NSRect(x: 0, y: 100, width: 100, height: 100), .left), (NSRect(x: 201, y: 100, width: 50, height: 100), .right),
            (NSRect(x: 100, y: 200, width: 100, height: 20), .above), (NSRect(x: 100, y: 0, width: 100, height: 99), .below),
            // Wider than the pane, as after a split of the pane's half.
            (NSRect(x: 0, y: 200, width: 300, height: 100), .above),
            // Both: in the other column, and higher or lower there.
            (NSRect(x: 0, y: 200, width: 100, height: 100), .left), (NSRect(x: 200, y: 0, width: 100, height: 50), .right),
        ]
        for (other, side) in others { XCTAssertEqual(PaneSide(of: other, from: pane), side, "\(other)") }
    }
}
