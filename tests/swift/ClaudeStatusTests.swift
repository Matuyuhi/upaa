import CUpaaCore
import XCTest
@testable import UpaaKit

/// When what Claude Code is doing gives a tab that is not shown the dot.
final class ClaudeStatusTests: XCTestCase {
    private func report(_ status: Int) throws -> ClaudeReport {
        try XCTUnwrap(ClaudeReport(TerminalSession.Status(status: UInt8(status), need: UInt8(UPAA_NEED_UNSAID),
                                                          app: "claude-code", message: "")))
    }

    func testATurnOverOrAQuestionIsNewsOnce() throws {
        let working = try report(UPAA_STATUS_WORKING)
        let done = try report(UPAA_STATUS_DONE)
        let blocked = try report(UPAA_STATUS_BLOCKED)
        let cases: [(now: ClaudeStatus, last: ClaudeReport?, file: ClaudeStatus?, news: Bool)] = [
            (.idle, nil, nil, false), // just started
            (.asking, nil, nil, true),
            (.working, nil, nil, false),
            (.idle, working, nil, true),
            (.asking, working, nil, true),
            (.working, done, nil, false),
            (.idle, done, nil, false),
            (.asking, blocked, nil, false),
            (.idle, nil, .working, true),
            (.asking, nil, .asking, false),
            (.idle, done, .working, false), // what it says comes before its status file
        ]
        for (now, last, file, news) in cases {
            XCTAssertEqual(now.isNews(after: last, file: file), news,
                           "\(now) after \(String(describing: last?.status)), file \(String(describing: file))")
        }
    }

    func testATurnThatEndsAfterALongSilenceIsNews() throws {
        var working = try report(UPAA_STATUS_WORKING)
        working.follow(received: 10, now: 0)
        working.follow(received: 10, now: 300)
        XCTAssertNil(working.current)
        XCTAssertTrue(ClaudeStatus.idle.isNews(after: working, file: nil))
    }
}
