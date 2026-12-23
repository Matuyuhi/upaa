import CUpaaCore
import XCTest
@testable import UpaaKit

/// Since when a pane's Claude Code has waited for the user.
final class ClaudeWaitTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1000)

    /// What a Claude Code that asks says of it.
    private func asking(_ message: String, need: Int = UPAA_NEED_PERMISSION) -> ClaudeReport? {
        ClaudeReport(TerminalSession.Status(status: UInt8(UPAA_STATUS_BLOCKED), need: UInt8(need), app: "claude-code",
                                            message: message))
    }

    /// What a look at the pane finds.
    private enum Look {
        case working
        /// It asks, as only its status file says.
        case unsaid
        case asking(String)
    }

    /// Since when it waits, in seconds from the first of the looks, which are a second apart.
    private func since(_ looks: [Look]) -> TimeInterval? {
        var wait: ClaudeWait?
        for (second, look) in looks.enumerated() {
            let now = start.addingTimeInterval(TimeInterval(second))
            switch look {
            case .working: wait = ClaudeWait(.working, said: nil, after: wait, now: now)
            case .unsaid: wait = ClaudeWait(.asking, said: nil, after: wait, now: now)
            case .asking(let line): wait = ClaudeWait(.asking, said: asking(line), after: wait, now: now)
            }
        }
        return wait?.since.timeIntervalSince(start)
    }

    func testOnlyOneThatAsksWaits() {
        for status in [nil, ClaudeStatus.idle, .working] {
            XCTAssertNil(ClaudeWait(status, said: nil, after: nil, now: start), "\(String(describing: status))")
        }
        XCTAssertEqual(ClaudeWait(.asking, said: nil, after: nil, now: start)?.since, start)
    }

    func testItHasWhatItAsksFor() {
        let wait = ClaudeWait(.asking, said: asking("Which color?", need: UPAA_NEED_ANSWER), after: nil, now: start)
        XCTAssertEqual(wait?.need, .answer)
        XCTAssertEqual(wait?.message, "Which color?")
        // Known only from its status file.
        let unsaid = ClaudeWait(.asking, said: nil, after: nil, now: start)
        XCTAssertEqual(unsaid?.need, .unsaid)
        XCTAssertEqual(unsaid?.message, "")
    }

    func testItWaitsFromWhenItStartedToAskUntilItIsAnswered() {
        let first = Look.asking("Run ls?"), other = Look.asking("Run zig build?")
        let cases: [(looks: [Look], since: TimeInterval, what: String)] = [
            ([first, first, first], 0, "the same question"),
            ([first, .working, first], 2, "asked again after it worked"),
            ([first, other, other], 1, "another question right after the first"),
            ([.unsaid, .unsaid, first], 0, "its line comes later than its status"),
            ([first, .unsaid, first], 0, "its line is gone for a look"),
        ]
        for (looks, expected, what) in cases { XCTAssertEqual(since(looks), expected, what) }
    }
}
