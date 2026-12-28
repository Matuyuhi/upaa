import AppKit
import XCTest
@testable import UpaaKit

/// Going to the tab that a Claude Code session is open in, from the list of past sessions (#734).
@MainActor
final class AppDelegateGoToSessionTests: XCTestCase {
    func testItsPaneGetsTheKeyboardInWhicheverWindowItIs() throws {
        let one = try WindowOfNumberedPanes(config: ""), two = try WindowOfNumberedPanes(config: "")
        two.tabs.newTab(nil)
        two.tabs.splitRight(nil)
        two.tabs.showTab(two.item(1))
        XCTAssertEqual(two.order, "1* 2+3")
        // Of one that waits for its turn to open again, no Claude Code has to run.
        two.tabs.tabs[1].resuming[ObjectIdentifier(two[2])] = (session: "b", cwd: "/usr")
        let windows = [one.tabs!, two.tabs!]
        XCTAssertFalse(AppDelegate.goTo("a", in: windows))
        XCTAssertEqual(two.order, "1* 2+3")
        XCTAssertFalse(two.window.isVisible)
        XCTAssertTrue(AppDelegate.goTo("b", in: windows))
        XCTAssertEqual(two.order, "1 2*+3")
        XCTAssertTrue(two.window.isVisible)
        XCTAssertFalse(one.window.isVisible)
        XCTAssertEqual(one.order, "1*")
        two.window.orderOut(nil)
    }
}
