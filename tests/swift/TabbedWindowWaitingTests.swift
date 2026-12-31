import CUpaaCore
import XCTest
@testable import UpaaKit

/// The tabs of a window where Claude Code waits for the user, or has finished.
@MainActor
final class TabbedWindowWaitingTests: XCTestCase {
    /// What Claude Code says it is doing in a pane, with no process of it. Its status files are read only as time goes on.
    private func say(_ status: Int, in pane: TerminalView) {
        pane.session.onStatus?(TerminalSession.Status(status: UInt8(status), need: UInt8(UPAA_NEED_PERMISSION),
                                                      app: "claude-code", message: ""))
    }

    func testATabWaitsAsItsPaneThatHasWaitedLongest() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.newTab(nil)
        window.tabs.splitRight(nil)
        XCTAssertEqual(window.order, "1 2+3*")
        func waiting() -> [Int32] { window.tabs.waitingTabs.map(\.pane) }
        XCTAssertEqual(waiting(), [])
        say(UPAA_STATUS_BLOCKED, in: window[3])
        say(UPAA_STATUS_BLOCKED, in: window[2])
        XCTAssertEqual(waiting(), [window[3].session.pid])
        say(UPAA_STATUS_BLOCKED, in: window[1])
        XCTAssertEqual(waiting(), [window[1].session.pid, window[3].session.pid], "in the tabs' order")
        say(UPAA_STATUS_WORKING, in: window[3])
        XCTAssertEqual(waiting(), [window[1].session.pid, window[2].session.pid], "answered")
        window.tabs.close(window[2])
        XCTAssertEqual(waiting(), [window[1].session.pid], "closed")
    }

    func testATabWhereClaudeCodeFinishedCountsUntilItIsLookedAt() throws {
        let window = try WindowOfNumberedPanes(config: "")
        for _ in 1...2 { window.tabs.newTab(nil) }
        window.tabs.showTab(window.item(1))
        XCTAssertEqual(window.order, "1* 2 3")
        // Only output, which has the same dot.
        window[2].onOutput?()
        for pane in [window[1], window[3]] {
            say(UPAA_STATUS_WORKING, in: pane)
            say(UPAA_STATUS_DONE, in: pane)
        }
        XCTAssertEqual(window.tabs.finishedPanes, [window[1].session.pid, window[3].session.pid],
                       "also the one shown, in a window behind another")
        window.tabs.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertEqual(window.tabs.finishedPanes, [window[3].session.pid], "the window came to the front")
        window.tabs.showTab(window.item(3))
        XCTAssertEqual(window.tabs.finishedPanes, [])
    }

    /// The window can be behind another then: a tab closes by itself once its shell ends.
    func testAnotherTabClosingLeavesTheMarkOfTheOneThatShows() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.newTab(nil)
        window.tabs.showTab(window.item(1))
        say(UPAA_STATUS_WORKING, in: window[1])
        say(UPAA_STATUS_DONE, in: window[1])
        window.tabs.close(window[2])
        XCTAssertEqual(window.order, "1*")
        XCTAssertEqual(window.tabs.finishedPanes, [window[1].session.pid])
    }
}
