import XCTest
@testable import UpaaKit

/// What goes into Claude Code's input for the output of a command, or for selected text.
final class TextForClaudeTests: XCTestCase {
    func testAnOutputGoesInAPasteOfItsOwnAfterTheCommandAndItsExitCode() throws {
        let text = try XCTUnwrap(TextForClaude(output: "one\n\n  two\n\n", of: "zig build -Dcpu=\"a b\"", code: 1))
        // As many line breaks as lines, which Claude Code counts.
        XCTAssertEqual(text.pastes, ["`zig build -Dcpu=\"a b\"` (exit 1): ", "one\n\n  two\n"])
        XCTAssertEqual(text.count, 3)
        XCTAssertFalse(text.isCut)
    }

    func testTheOutputOfACommandThatRunsSaysSoInPlaceOfTheExitCode() throws {
        let text = try XCTUnwrap(TextForClaude(output: "one\n", of: "npm run dev", code: nil))
        XCTAssertEqual(text.pastes, ["`npm run dev` (still running): ", "one\n"])
    }

    func testAMenuShowsTheStartOfALongCommand() {
        let longest = String(repeating: "x", count: 60)
        for (line, shown) in [("make", "make"), ("a\nb", "a^Jb"), (longest, longest), (longest + "x", longest + "…")] {
            XCTAssertEqual(TextForClaude(output: "one", of: line, code: 0)?.shortCommand, shown)
        }
        XCTAssertNil(TextForClaude(selection: "one")?.shortCommand)
    }

    func testOnlyTheLast200LinesGo() throws {
        let output = (1...1840).map { "line \($0)" }.joined(separator: "\n")
        let text = try XCTUnwrap(TextForClaude(output: output, of: "make", code: 0))
        XCTAssertTrue(text.pastes[1].hasPrefix("line 1641\n"))
        XCTAssertTrue(text.pastes[1].hasSuffix("line 1840\n"))
        XCTAssertEqual(text.count, 1840)
        XCTAssertTrue(text.isCut)
        // The scrollback lost the start of a short one.
        XCTAssertEqual(TextForClaude(output: "one", of: "make", code: 0, lostStart: true)?.isCut, true)
    }

    /// Of which upaa read --last says that they are not all (#728).
    func testOnlyAnOutputThatIsCutSaysHowMuchOfItGoes() {
        func lines(_ count: Int) -> String { (1...count).map { "line \($0)" }.joined(separator: "\n") }
        let cases: [(output: String, lostStart: Bool, share: String?)] = [
            ("one", false, nil), (lines(200), false, nil), (lines(201), false, "last 200 of 201 lines"),
            (lines(1840), false, "last 200 of 1840 lines"),
            // The scrollback lost the start.
            (lines(3), true, "last 3 of more than 3 lines"), (lines(1840), true, "last 200 of more than 1840 lines"),
            // Few lines with more characters than go, and one line of them.
            (Array(repeating: String(repeating: "x", count: 9_000), count: 3).joined(separator: "\n"), false, "last 2 of 3 lines"),
            (String(repeating: "x", count: 20_000), false, nil), (String(repeating: "x", count: 20_001), false, "last 20000 characters"),
        ]
        for (output, lostStart, share) in cases {
            XCTAssertEqual(TextForClaude(output: output, of: "make", code: 0, lostStart: lostStart)?.share, share, "\(output.prefix(20))")
        }
    }

    func testNothingButBlankLinesDoesNotGo() {
        for blank in ["", "\n", " \n  \n"] {
            XCTAssertNil(TextForClaude(output: blank, of: "true", code: 0), blank.debugDescription)
            XCTAssertNil(TextForClaude(selection: blank), blank.debugDescription)
        }
    }

    /// Claude Code reads a file for each @ after a space or a full-width character, also in what is pasted.
    func testNoFileIsNamedAndNothingUnseenGoes() throws {
        let text = try XCTUnwrap(TextForClaude(output: "@one 、@two a@b.c\n\u{1B}[201~\u{202E}x", of: "cat @three \u{1B}", code: 0))
        XCTAssertEqual(text.pastes, ["`cat \\@three ^[` (exit 0): ", "\\@one 、\\@two a@b.c\n^[[201~<U+202E>x\n"])
    }

    /// A / or ! at the start of its input is a command to Claude Code.
    func testASelectionGoesAloneAfterASpace() throws {
        XCTAssertEqual(try XCTUnwrap(TextForClaude(selection: "!rm -rf build")).pastes, [" !rm -rf build "])
        XCTAssertEqual(try XCTUnwrap(TextForClaude(selection: "/one\ntwo\n")).pastes, [" /one\ntwo\n"])
    }
}
