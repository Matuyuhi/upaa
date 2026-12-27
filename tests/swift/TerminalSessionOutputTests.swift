import XCTest
@testable import UpaaKit

/// What the last command printed, as Swift reads it from the core.
@MainActor
final class TerminalSessionOutputTests: XCTestCase {
    /// A session whose program reports a command as upaa's startup files do, and then says ready.
    private func session(after command: String, printing script: String) throws -> TerminalSession {
        let session = try TerminalSession(cols: 80, rows: 24, command: """
            printf '\\033]7385;run=%s;\(command)\\007' "$UPAA_REPORT_KEY"; \(script)
            printf '\\033]7385;end=%s;2\\007ready' "$UPAA_REPORT_KEY"; read _
            """)
        XCTAssertTrue(session.waitForText("ready"))
        return session
    }

    func testALongOutputIsReadWhole() throws {
        let session = try session(after: "make", printing: "seq -f 'a line that is long enough to fill the room %g' 1 3000")
        let output = try XCTUnwrap(session.output)
        XCTAssertEqual(output.code, 2)
        XCTAssertEqual(session.command(of: output), "make")
        let lines = session.text(of: output).split(separator: "\n")
        XCTAssertEqual(lines.count, 3000)
        XCTAssertEqual(lines.last, "a line that is long enough to fill the room 3000")
    }

    func testACommandLineTooLongToKeepIsCutBetweenCharacters() throws {
        let session = try session(after: String(repeating: "あ", count: 200), printing: "echo one")
        let command = session.command(of: try XCTUnwrap(session.output))
        XCTAssertTrue(command.hasSuffix("あ…"), command)
        XCTAssertTrue(command.dropLast().allSatisfy { $0 == "あ" }, command)
    }
}
