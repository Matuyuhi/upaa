import CUpaaCore
import XCTest
@testable import UpaaKit

/// The tabs where Claude Code waits: their order, and their rows in the list.
final class WaitingTabTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    /// A tab that has waited so many seconds.
    private func tab(_ pane: Int32, waited: TimeInterval, title: String = "API review", line: String = "",
                     need: Int = UPAA_NEED_PERMISSION) throws -> WaitingTab {
        let said = ClaudeReport(TerminalSession.Status(status: UInt8(UPAA_STATUS_BLOCKED), need: UInt8(need),
                                                       app: "claude-code", message: line))
        let wait = ClaudeWait(.asking, said: said, after: nil, now: now.addingTimeInterval(-waited))
        return WaitingTab(pane: pane, title: title, wait: try XCTUnwrap(wait))
    }

    func testTheLongestWaitComesFirst() throws {
        let tabs = [try tab(1, waited: 60), try tab(2, waited: 240), try tab(3, waited: 5)]
        XCTAssertEqual(WaitingTab.order(tabs).map(\.pane), [2, 1, 3])
    }

    func testGoesFromEachToTheNextAndAround() throws {
        let tabs = [try tab(2, waited: 240), try tab(1, waited: 60), try tab(3, waited: 5)]
        let cases: [(from: Int32?, to: Int32)] = [
            (2, 1), (1, 3), (3, 2),
            // From a pane that does not wait, such as one just answered, or from another app.
            (9, 2), (nil, 2),
        ]
        for (from, to) in cases {
            XCTAssertEqual(WaitingTab.next(after: from, waiting: tabs, finished: [7]), to, "from \(String(describing: from))")
        }
        XCTAssertEqual(WaitingTab.next(after: 2, waiting: [tabs[0]], finished: [7]), 2, "the only one")
    }

    func testGoesToOneThatFinishedOnlyWithNoneWaiting() throws {
        XCTAssertEqual(WaitingTab.next(after: 9, waiting: [try tab(2, waited: 5)], finished: [7, 8]), 2)
        XCTAssertEqual(WaitingTab.next(after: 9, waiting: [], finished: [7, 8]), 7)
        XCTAssertNil(WaitingTab.next(after: 9, waiting: [], finished: []))
    }

    func testTheRowSaysWhatItAsksAndForHowLong() throws {
        XCTAssertEqual(try tab(1, waited: 299, line: "Run zig build test?").row(now: now).string,
                       "API review\t4m\nWaiting for permission  Run zig build test?")
        XCTAssertEqual(try tab(1, waited: 45, need: UPAA_NEED_ANSWER).row(now: now).string, "API review\t45s\nQuestion")
        // The clock was set back.
        XCTAssertEqual(try tab(1, waited: -10, need: UPAA_NEED_LOGIN).row(now: now).string, "API review\t0s\nWaiting for login")
    }

    func testTheLineSaysWhatItWaitsForAlsoAfterALongTitle() throws {
        XCTAssertEqual(try tab(1, waited: 299, line: "Run zig build test?").line, "API review · Waiting for permission")
        XCTAssertEqual(try tab(1, waited: 5, need: UPAA_NEED_ANSWER).line, "API review · Question")
        let long = try tab(1, waited: 5, title: String(repeating: "長い名前 long ", count: 1000)).line
        XCTAssertTrue(long.hasPrefix("長い名前") && long.hasSuffix("… · Waiting for permission"), long)
        XCTAssertLessThanOrEqual(NSAttributedString(string: long, attributes: [.font: NSFont.menuFont(ofSize: 0)]).size().width,
                                 WaitingTab.rowWidth + 1)
    }

    func testALongTitleAndLineAreCutToTheRow() throws {
        let long = String(repeating: "長い名前 long ", count: 1000)
        let lines = try tab(1, waited: 7200, title: long, line: long).row(now: now).string.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("長い名前") && lines[0].hasSuffix("…\t2h"), lines[0])
        XCTAssertTrue(lines[1].hasPrefix("Waiting for permission  長い名前") && lines[1].hasSuffix("…"), lines[1])
        let width = try tab(1, waited: 7200, title: long, line: long).row(now: now).size().width
        XCTAssertLessThanOrEqual(width, WaitingTab.rowWidth + 1)
    }
}
