import XCTest
@testable import UpaaKit

/// A session with a program of its own on a terminal.
@MainActor
final class TerminalSessionTests: XCTestCase {
    /// How long the program may take to do what is waited for.
    private static let limit: TimeInterval = 5

    /// Waits until the file holds the text, and gives what it holds then, or once the time is over.
    private func content(of file: URL, expecting text: String) async throws -> String? {
        let deadline = Date().addingTimeInterval(Self.limit)
        while true {
            let found = try? String(contentsOf: file, encoding: .utf8)
            if found == text || Date() > deadline { return found }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Claude Code takes a long text for a paste together with a Return that comes with it, and does not send it. Two
    /// texts from two commands must not end up in one message either, and one for a closed pane is not typed (#405).
    func testSubmittedTextsAndTheirReturnsComeOneByOne() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (ready, typed) = (folder.appendingPathComponent("ready"), folder.appendingPathComponent("typed"))
        // Reads the keys as they come, as Claude Code does, and ends each read with a bar.
        let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: """
            stty raw -echo; echo > '\(ready.path)'
            for _ in 1 2 3 4; do dd bs=4096 count=1 2> /dev/null; printf '|'; done > '\(typed.path)'
            """))
        let start = try await content(of: ready, expecting: "\n")
        XCTAssertEqual(start, "\n")
        // The pane of the second closes before its turn.
        let submits = [("fix the build", true), ("lost", false), ("run the tests", true)].map { text, open in
            (open, Task { await session.submit(text) { open } })
        }
        for (open, submit) in submits {
            let typed = await submit.value
            XCTAssertEqual(typed, open)
        }
        let expected = "fix the build|\r|run the tests|\r|"
        let reads = try await content(of: typed, expecting: expected)
        XCTAssertEqual(reads, expected)
    }

    /// upaa shows the title a program sets, and the name it was started by (#443), among its own words, on one line (#524).
    func testATitleOrANameDoesNotChangeTheDirectionOfTheTextAroundItOrStartANewLine() throws {
        let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: "/bin/sh"))
        // "a", U+202E (right to left from here on), U+2028 and U+0085 (each a new line), "b".
        session.write(#"n=$(printf 'a\342\200\256\342\200\250\302\205b'); (printf '\033]2;%s\007' "$n"; exec -a "$n" sleep 600)"# + "\n")
        let started = expectation(for: NSPredicate { _, _ in session.title != nil && session.running == "ab" }, evaluatedWith: nil)
        wait(for: [started], timeout: Self.limit)
        XCTAssertEqual(session.title, "ab")
        XCTAssertEqual(session.programs, ["ab"])
    }
}
