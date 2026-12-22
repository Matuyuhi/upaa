import XCTest
@testable import UpaaKit

/// Why a tab that is not shown has the dot.
final class UnseenTests: XCTestCase {
    func testOnlyATurnThatEndedIsFinishedAndStaysSo() {
        let cases: [(last: Unseen?, claude: ClaudeStatus, reason: Unseen)] = [
            (nil, .idle, .finished),
            (nil, .asking, .output), // gone while it asks, it has not finished
            (.output, .idle, .finished),
            (.output, .asking, .output),
            (.finished, .idle, .finished),
            (.finished, .asking, .finished),
        ]
        for (last, claude, reason) in cases {
            XCTAssertEqual(Unseen(after: last, claude: claude), reason, "\(claude) after \(String(describing: last))")
        }
    }

    func testOnlyATurnThatEndedStillCountsOnceAnotherClaudeCodeStarts() {
        XCTAssertNil(Unseen.output.afterClaudeStarts)
        XCTAssertEqual(Unseen.finished.afterClaudeStarts, .finished)
    }
}
