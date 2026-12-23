import AppKit
import XCTest
@testable import UpaaKit

/// The number of waiting tabs beside the tab list's heading.
@MainActor
final class WaitingBadgeTests: XCTestCase {
    func testItIsThereOnlyWhileATabWaitsAndSaysHowMany() throws {
        let badge = WaitingBadge()
        XCTAssertTrue(badge.isHidden)
        badge.count = 2
        XCTAssertFalse(badge.isHidden)
        let button = try XCTUnwrap(badge.subviews.first { $0.accessibilityRole() == .menuButton })
        XCTAssertEqual(button.accessibilityLabel(), "Tabs where Claude is waiting: 2")
        badge.count = 0
        XCTAssertTrue(badge.isHidden)
    }
}
