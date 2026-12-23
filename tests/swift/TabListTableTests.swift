import XCTest
@testable import UpaaKit

/// Where a row dragged in the tab list goes.
@MainActor
final class TabListTableTests: XCTestCase {
    func testARowGoesWhereItsMiddleIsUpToTheFirstAndLastPlaces() {
        let middles: [CGFloat] = [20, 60, 100]
        // Its picture stops with its middle at the first and the last place's.
        for (own, at, place) in [(0, 20, 0), (0, 58, 0), (0, 62, 1), (0, 100, 2), (1, 60, 1), (1, 22, 1), (1, 20, 0), (1, 100, 2),
                                 (2, 100, 2), (2, 62, 2), (2, 58, 1), (2, 20, 0)] {
            XCTAssertEqual(TabListTable.place(of: own, at: CGFloat(at), among: middles), place, "\(own) at \(at)")
        }
    }
}
