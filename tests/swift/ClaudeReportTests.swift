import CUpaaCore
import XCTest
@testable import UpaaKit

/// What Claude Code says it is doing (OSC 7501).
final class ClaudeReportTests: XCTestCase {
    private func report(_ status: Int, need: Int = UPAA_NEED_UNSAID, app: String = "claude-code",
                        message: String = "") -> ClaudeReport? {
        ClaudeReport(TerminalSession.Status(status: UInt8(status), need: UInt8(need), app: app, message: message))
    }

    func testStatuses() {
        XCTAssertEqual(report(UPAA_STATUS_WORKING)?.status, .working)
        XCTAssertEqual(report(UPAA_STATUS_BLOCKED)?.status, .asking)
        for over in [UPAA_STATUS_IDLE, UPAA_STATUS_DONE, UPAA_STATUS_FAILED] {
            XCTAssertEqual(report(over)?.status, .idle, "a turn done or failed is over")
        }
    }

    func testTakenOffOrAnotherProgramIsNone() {
        XCTAssertNil(report(UPAA_STATUS_CLEAR))
        XCTAssertNil(report(UPAA_STATUS_WORKING, app: "codex"))
        XCTAssertNil(report(UPAA_STATUS_WORKING, app: ""))
    }

    func testWhatItAsksFor() {
        let blocked = UPAA_STATUS_BLOCKED
        XCTAssertEqual(report(blocked, need: UPAA_NEED_PERMISSION)?.need, .permission)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_ANSWER)?.need, .answer)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_LOGIN)?.need, .login)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_UNSAID)?.need, .unsaid)
    }

    func testTheLineOnlyWhileItAsks() {
        let asking = report(UPAA_STATUS_BLOCKED, need: UPAA_NEED_PERMISSION, message: "Run zig build test?")
        XCTAssertEqual(asking?.message, "Run zig build test?")
        let working = report(UPAA_STATUS_WORKING, need: UPAA_NEED_PERMISSION, message: "Run zig build test?")
        XCTAssertEqual(working?.message, "")
        XCTAssertEqual(working?.need, .unsaid)
    }

    func testInvisibleFormattingIsTakenOut() {
        // A change of direction (U+202E) could make the line read as something else.
        let asking = report(UPAA_STATUS_BLOCKED, message: "rm \u{202E}txt.exe\u{200B} -rf 日本語")
        XCTAssertEqual(asking?.message, "rm txt.exe -rf 日本語")
    }

    /// When the tests' reports come, on the clock follow is given.
    private let start: TimeInterval = 1000

    func testSilentAtWorkForFiveMinutesItIsNoLongerShown() throws {
        var working = try XCTUnwrap(report(UPAA_STATUS_WORKING))
        working.follow(received: 10, now: start)
        working.follow(received: 10, now: start + 299)
        XCTAssertEqual(working.current, .working)
        working.follow(received: 10, now: start + 300)
        XCTAssertNil(working.current)
    }

    func testAnyOutputAtWorkStartsTheFiveMinutesAgain() throws {
        var working = try XCTUnwrap(report(UPAA_STATUS_WORKING))
        working.follow(received: 10, now: start)
        working.follow(received: 11, now: start + 299)
        working.follow(received: 11, now: start + 598)
        XCTAssertEqual(working.current, .working)
        working.follow(received: 11, now: start + 599)
        XCTAssertNil(working.current)
    }

    func testOutputAfterTheSilenceDoesNotShowItAgain() throws {
        // As from the far shell, left by a Claude Code that was killed. Only Claude Code's next report shows it.
        var working = try XCTUnwrap(report(UPAA_STATUS_WORKING))
        working.follow(received: 10, now: start)
        working.follow(received: 10, now: start + 300)
        working.follow(received: 20, now: start + 303)
        XCTAssertNil(working.current)
    }

    func testOneThatWaitsOrIsDoneMayBeSilent() throws {
        for status in [UPAA_STATUS_BLOCKED, UPAA_STATUS_IDLE, UPAA_STATUS_DONE, UPAA_STATUS_FAILED] {
            var said = try XCTUnwrap(report(status))
            said.follow(received: 10, now: start)
            said.follow(received: 10, now: start + 86400)
            XCTAssertEqual(said.current, said.status, "\(status)")
        }
    }
}
