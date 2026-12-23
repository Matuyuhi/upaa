import XCTest
@testable import UpaaKit

/// What a program reports outside its text, as it reaches the main thread.
@MainActor
final class TerminalSessionEventsTests: XCTestCase {
    /// The session of a script that then waits, so that it does not end before the test.
    private func run(_ script: String) throws -> TerminalSession {
        try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: script + "\nread _"))
    }

    /// Runs what waits for the main thread, in its order.
    private func runWhatWaits() {
        let ran = expectation(description: "the main queue ran")
        DispatchQueue.main.async { ran.fulfill() }
        wait(for: [ran], timeout: 5)
    }

    /// A program that reports thousands of times while the main thread is busy does not pile them up there (#270, #300).
    func testWhatWaitsForTheMainThreadArrivesOnceAndIsTheNewest() throws {
        let session = try run(#"""
            i=0
            while [ $i -lt 1000 ]; do
              i=$((i+1))
              printf '\007\033]2;title %s\007\033]777;notify;from;%s\007\033]7501;state=working:app=app%s\007' $i $i $i
            done
            printf '\033]9;4;1;10\007\033]9;4;1;30\007done'
            """#)
        var bells = 0, titles: [String?] = [], notices: [String] = [], progress: [Double?] = [], apps: [String] = []
        session.onBell = { bells += 1 }
        session.onTitle = { titles.append(session.title) }
        session.onNotify = { notices.append("\($0) \($1)") }
        session.onProgress = { progress.append(session.progress?.done) }
        session.onStatus = { apps.append($0.app) }
        XCTAssertTrue(session.waitForText("done"))
        runWhatWaits()
        XCTAssertEqual(bells, 1)
        XCTAssertEqual(titles, ["title 1000"])
        XCTAssertEqual(notices, ["from 1000"])
        XCTAssertEqual(progress, [0.3])
        XCTAssertEqual(apps, ["app1000"])
    }

    func testOnesThatComeLaterArriveToo() throws {
        let session = try run(#"printf '\007first'; read _; printf '\007second'"#)
        var bells = 0
        session.onBell = { bells += 1 }
        XCTAssertTrue(session.waitForText("first"))
        runWhatWaits()
        session.write("\n")
        XCTAssertTrue(session.waitForText("second"))
        runWhatWaits()
        XCTAssertEqual(bells, 2)
    }

    /// OSC 9;4: one that fails or pauses without a percentage stays where the last report had it.
    func testAProgressReportWithoutAPercentageKeepsTheLastOne() throws {
        let reports: [(String, TerminalSession.Progress?)] = [
            ("2", .init(done: 1, failed: true)), ("0", nil),
            ("1;40", .init(done: 0.4)), ("2", .init(done: 0.4, failed: true)), ("4", .init(done: 0.4)),
            ("3", .init(done: nil)), ("1;0", .init(done: 0)), ("1;100", .init(done: 1)), ("0", nil),
        ]
        let session = try run(#"""
            n=0
            for report in \#(reports.map { "'\($0.0)'" }.joined(separator: " ")); do
              n=$((n+1))
              printf '\033]9;4;%s\007report-%s.' "$report" $n
              read _
            done
            """#)
        for (index, (report, expected)) in reports.enumerated() {
            XCTAssertTrue(session.waitForText("report-\(index + 1)."), report)
            runWhatWaits()
            XCTAssertEqual(session.progress, expected, "\(index): \(report)")
            session.write("\n")
        }
    }

    /// Also when the last one has not reached the main thread yet (#456).
    func testAProgressReportWithoutAPercentageKeepsTheOneThatWaits() throws {
        let cases: [([String], TerminalSession.Progress)] = [
            (["1;40", "2"], .init(done: 0.4, failed: true)), (["1;40", "4", "2"], .init(done: 0.4, failed: true)),
            (["1;40", "0", "4"], .init(done: 1)),
        ]
        for (reports, expected) in cases {
            let session = try run("printf '" + reports.map { #"\033]9;4;\#($0)\007"# }.joined() + "done'")
            var heard = 0
            session.onProgress = { heard += 1 }
            XCTAssertTrue(session.waitForText("done"))
            runWhatWaits()
            XCTAssertEqual(session.progress, expected, "\(reports)")
            XCTAssertEqual(heard, 1, "\(reports)")
        }
    }

    /// Not only the newest: a command that starts at once does not hide how the one before it ended.
    func testEachCommandsStartAndEndArrive() throws {
        let session = try run(#"""
            for code in 0 2; do
              printf '\033]7385;run=%s;make %s\007\033]7385;end=%s;%s\007' "$UPAA_REPORT_KEY" $code "$UPAA_REPORT_KEY" $code
            done
            printf done
            """#)
        var heard: [CommandEnd?] = []
        session.onCommand = { heard.append($0) }
        XCTAssertTrue(session.waitForText("done"))
        runWhatWaits()
        XCTAssertEqual(heard.map { $0.map { "\($0.name) \($0.code)" } }, [nil, "make 0", nil, "make 2"])
        XCTAssertEqual(session.lastCommand?.code, 2)
    }

    func testACommandThatRunsHasNoResultOfTheOneBeforeIt() throws {
        let session = try run(#"""
            printf '\033]7385;run=%s;make\007\033]7385;end=%s;2\007' "$UPAA_REPORT_KEY" "$UPAA_REPORT_KEY"
            printf '\033]7385;run=%s;make\007done' "$UPAA_REPORT_KEY"
            """#)
        XCTAssertTrue(session.waitForText("done"))
        runWhatWaits()
        XCTAssertNil(session.lastCommand)
    }

    func testASubmittedCommandDoesNotPassForTheOneBeforeIt() throws {
        let session = try run(#"""
            printf '\033]7385;run=%s;make\007\033]7385;end=%s;0\007done' "$UPAA_REPORT_KEY" "$UPAA_REPORT_KEY"
            """#)
        XCTAssertTrue(session.waitForText("done"))
        runWhatWaits()
        XCTAssertEqual(session.lastCommand?.code, 0)
        let submitted = expectation(description: "the command was typed")
        Task {
            _ = await session.submit("make test") { true }
            submitted.fulfill()
        }
        wait(for: [submitted], timeout: 5)
        XCTAssertNil(session.lastCommand)
    }

    func testTheShellsEndIsHeard() throws {
        let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: "exit 3"))
        let ended = expectation(description: "the shell ended")
        session.onExit = { ended.fulfill() }
        wait(for: [ended], timeout: 5)
    }
}
