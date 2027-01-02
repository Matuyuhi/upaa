import XCTest
@testable import UpaaKit

/// The mark on a folded pane's chip (#815).
final class PaneStateTests: XCTestCase {
    func testAClaudeCodeComesBeforeWhatRunsAndThatBeforeTheLastCommand() {
        let succeeded = CommandEnd(typed: "ls", code: 0, ran: 1), failed = CommandEnd(typed: "ls", code: 130, ran: 1)
        let cases: [(claude: ClaudeStatus?, isRunning: Bool, last: CommandEnd?, state: PaneState)] = [
            (.asking, true, nil, .asking(.permission)), (.working, true, nil, .running), (.idle, true, nil, .idle),
            (nil, true, nil, .running), (nil, true, failed, .running),
            (nil, false, succeeded, .succeeded), (nil, false, failed, .failed(code: 130)),
            // In bash, or before the first command.
            (nil, false, nil, .idle),
        ]
        for entry in cases {
            XCTAssertEqual(PaneState(claude: entry.claude, need: .permission, isRunning: entry.isRunning, last: entry.last), entry.state, "\(entry)")
        }
    }
}
