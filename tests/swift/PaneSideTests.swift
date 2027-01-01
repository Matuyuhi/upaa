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

    /// The small map of the menu is not heard.
    func testPanesOfTheSameNameAreSaidDifferently() {
        let pane = NSRect(x: 100, y: 100, width: 100, height: 100)
        func name(_ number: Int) -> String { String(localized: "number \(number), \("make")") }
        func right(_ y: CGFloat, height: CGFloat) -> NSRect { NSRect(x: 201, y: y, width: 100, height: height) }
        let make = "make", above = NSRect(x: 100, y: 201, width: 100, height: 50)
        let cases: [(frames: [NSRect], said: [String])] = [
            ([right(151, height: 49), right(100, height: 50)],
             [String(localized: "Top right: \(make)"), String(localized: "Bottom right: \(make)")]),
            ([NSRect(x: 0, y: 150, width: 99, height: 50), NSRect(x: 0, y: 100, width: 99, height: 49)],
             [String(localized: "Top left: \(make)"), String(localized: "Bottom left: \(make)")]),
            ([NSRect(x: 0, y: 201, width: 149, height: 50), NSRect(x: 150, y: 201, width: 150, height: 50)],
             [String(localized: "Top left: \(make)"), String(localized: "Top right: \(make)")]),
            ([NSRect(x: 0, y: 0, width: 149, height: 99), NSRect(x: 150, y: 0, width: 150, height: 99)],
             [String(localized: "Bottom left: \(make)"), String(localized: "Bottom right: \(make)")]),
            // Beside each other on the same side, more than two, and with one on another side.
            ([right(100, height: 100), NSRect(x: 302, y: 100, width: 50, height: 100)],
             [String(localized: "Right: \(name(1))"), String(localized: "Right: \(name(2))")]),
            ([right(168, height: 32), right(134, height: 33), right(100, height: 33)],
             (1...3).map { String(localized: "Right: \(name($0))") }),
            ([above, right(151, height: 49), right(100, height: 50)],
             [String(localized: "Above: \(make)"), String(localized: "Right: \(name(1))"), String(localized: "Right: \(name(2))")]),
            ([above], [String(localized: "Above: \(make)")]), ([], []),
        ]
        for (frames, said) in cases {
            XCTAssertEqual(PaneSide.spoken(frames.map { (make, $0) }, from: pane), said, "\(frames)")
        }
    }
}
