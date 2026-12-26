import XCTest
@testable import UpaaKit

/// How the question before a text is typed divides the text into lines, and how much of a long one it shows.
@MainActor
final class TypedLinesTests: XCTestCase {
    /// The lines as one string each, with the mark of the line break.
    private func shown(_ text: String, keepsNewlines: Bool = false) -> [String] {
        TypedLines(text, keepsNewlines: keepsNewlines).shown.map { $0.text + ($0.end ?? "") }
    }

    func testEachLineBreakEndsALine() {
        let texts: [(String, [String])] = [
            ("", []),
            ("ls", ["ls"]),
            ("\n", ["↵"]),
            ("cd ~/web\nnpm ci\n", ["cd ~/web↵", "npm ci↵"]),
            ("cd ~/web\n\nnpm ci", ["cd ~/web↵", "↵", "npm ci"]),
            // A carriage return alone, and in a file from Windows.
            ("a\rb\r", ["a↵", "b↵"]),
            ("a\r\nb\r\n", ["a^M↵", "b^M↵"]),
            ("a\n\rb\r\r\n", ["a↵", "↵", "b↵", "^M↵"]),
            // What other programs end a line at, and the shell does not.
            ("a\u{2028}b\u{85}c\u{b}d", ["a<U+2028>b<U+85>c^Kd"]),
        ]
        for (text, lines) in texts { XCTAssertEqual(shown(text), lines, text.debugDescription) }
    }

    /// upaa send types a newline as it is, which does not send a message to Claude Code. A Return does.
    func testANewlineThatIsKeptIsNotShownAsReturn() {
        XCTAssertEqual(shown("one\ntwo\n", keepsNewlines: true), ["one^J", "two^J"])
        XCTAssertEqual(shown("one\n\r", keepsNewlines: true), ["one^J", "↵"])
        XCTAssertEqual(shown("one\r\ntwo\r", keepsNewlines: true), ["one^M^J", "two↵"])
    }

    /// A program that reads the clipboard only gets the text, so ↵, which means that Return is pressed, would be wrong.
    func testATextForAProgramHasNoMarksForItsNewlines() {
        func lines(_ text: String) -> TypedLines { TypedLines(text, marksNewlines: false) }
        for (text, shown) in [("one\ntwo\n", ["one", "two"]), ("one\r\ntwo\r", ["one^M", "two^M"])] {
            XCTAssertEqual(lines(text).shown.map { $0.text + ($0.end ?? "") }, shown, text.debugDescription)
        }
        // The last line shown ends there, though without a mark, so what is left out is lines and not the rest of it.
        let many = lines(String(repeating: "ls\n", count: 201))
        XCTAssertEqual(many.linesLeft, 1)
        XCTAssertEqual(many.charactersLeft, 0)
    }

    func testEachFileIsALineAlsoWithALineBreakInItsName() {
        let few = TypedLines(files: ["/tmp/two\\ words", "/tmp/a\nb"])
        XCTAssertEqual(few.shown.map(\.text), ["/tmp/two\\ words", "/tmp/a^Jb"])
        XCTAssertEqual(few.shown.map(\.end), [nil, nil])
        XCTAssertEqual(few.linesLeft, 0)
        let many = TypedLines(files: Array(repeating: "/tmp/a", count: 201))
        XCTAssertEqual(many.shown.count, 200)
        XCTAssertEqual(many.linesLeft, 1)
    }

    func testWhatWouldNotBeSeenIsMarkedInItsPlace() throws {
        // After an emoji, which counts as two in an NSRange.
        let line = try XCTUnwrap(TypedLines("👍 git\u{200b} \u{1b}[31m\n").shown.first)
        XCTAssertEqual(line.text, "👍 git<U+200B> ^[[31m")
        XCTAssertEqual(line.unseen.map { (line.text as NSString).substring(with: $0) }, ["<U+200B>", "^["])
    }

    func testTheRestOfManyLinesIsCounted() {
        for (count, end, left) in [(199, "\n", 0), (200, "\n", 0), (200, "", 0), (201, "\n", 1), (201, "", 1), (1234, "\r", 1034), (1234, "\r\n", 1034)] {
            let text = Array(repeating: "ls", count: count).joined(separator: end.isEmpty ? "\n" : end) + end
            let lines = TypedLines(text)
            XCTAssertEqual(lines.shown.count, min(count, 200))
            XCTAssertEqual(lines.linesLeft, left, "\(count) lines")
            XCTAssertEqual(lines.charactersLeft, 0)
        }
    }

    func testTheRestOfALongLineIsCounted() {
        let most = 20_000
        for (first, length, left) in [("", most, 0), ("", most + 1, 1), ("", 2_000_000, 2_000_000 - most), ("ls\n", most, 2)] {
            let lines = TypedLines(first + String(repeating: "あ", count: length))
            XCTAssertEqual(lines.shown.reduce(0) { $0 + $1.text.count }, min(length, most))
            XCTAssertEqual(lines.charactersLeft, left)
            XCTAssertEqual(lines.linesLeft, 0)
        }
    }

    /// The box does not show the ↵ of upaa send --enter when the text is longer than what it shows.
    func testAReturnAfterTheLinesShownIsFound() {
        let lines = String(repeating: "ls\n", count: 200), characters = String(repeating: "a", count: 20_000)
        let texts: [(String, Bool)] = [
            (lines + "ls\r", true), (lines + "\r", true), (characters + "\r", true),
            (lines + "ls\n", false), (lines + "one\rtwo", false), (lines, false), ("ls\r", false),
        ]
        for (text, found) in texts {
            XCTAssertEqual(TypedLines(text, keepsNewlines: true).endsWithReturn, found, text.suffix(8).debugDescription)
        }
        XCTAssertFalse(TypedLines(lines + "ls\r").endsWithReturn)
    }

    /// Every Return that a paste sends shows, as ↵ or as ^M, and at its place in the text.
    func testAReturnIsShownWhereThePastePressesIt() throws {
        let text = "one\ntwo\r\n\nthree\rfour"
        let bytes = text.utf8.count
        let session = try TerminalSession(cols: 80, rows: 24, command: """
            stty raw -echo; printf ready; head -c \(bytes) | tr '\\r\\n' 'RN'; exec sleep 600
            """)
        XCTAssertTrue(session.waitForText("ready"))
        XCTAssertEqual(session.paste(text, allowUnsafe: true), .pasted)
        let returns = shown(text).joined().replacingOccurrences(of: "^M", with: "R").replacingOccurrences(of: "↵", with: "R")
        XCTAssertTrue(session.waitForText("ready" + returns), session.plainText())
    }

    func testOfALongOutputTheLastLinesAreShown() {
        for (count, before) in [(1, 0), (199, 0), (200, 0), (201, 1), (1840, 1640)] {
            let lines = TypedLines(endOf: (1...count).map { "line \($0)" }.joined(separator: "\n") + "\n\n  \n")
            XCTAssertEqual(lines.shown.last?.text, "line \(count)", "without the blank lines at the end")
            XCTAssertEqual(lines.shown.first?.text, "line \(before + 1)")
            XCTAssertEqual(lines.linesBefore, before)
            XCTAssertEqual(lines.charactersBefore, 0)
        }
        for blank in ["", "\n", "  \n\n"] { XCTAssertEqual(TypedLines(endOf: blank).shown, [], blank.debugDescription) }
    }

    func testOfAnOutputWithLongLinesTheLastOnesThatFitAreShown() {
        let half = String(repeating: "あ", count: 10_000), most = String(repeating: "a", count: 20_000)
        // Two lines of half the most, but not three, and of one endless line its end.
        let lines = TypedLines(endOf: [half, half, half].joined(separator: "\n"))
        XCTAssertEqual(lines.shown.map(\.text), [half, half])
        XCTAssertEqual(lines.linesBefore, 1)
        for (text, shown, before) in [(most, most, 0), ("b" + most, most, 1), ("one\n" + "b" + most, most, 1)] {
            let lines = TypedLines(endOf: text)
            XCTAssertEqual(lines.shown.map(\.text), [shown])
            XCTAssertEqual(lines.charactersBefore, before)
        }
    }
}
