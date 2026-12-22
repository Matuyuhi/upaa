import XCTest
@testable import UpaaKit

/// A session with a program of its own on a terminal.
final class TerminalSessionTests: XCTestCase {
    /// How long the program may take to do what is waited for.
    private static let limit: TimeInterval = 5

    /// Waits until the file holds the text, and gives what it holds then, or once the time is over.
    private func content(of file: URL, expecting text: String) -> String? {
        let deadline = Date().addingTimeInterval(Self.limit)
        while true {
            let found = try? String(contentsOf: file, encoding: .utf8)
            if found == text || Date() > deadline { return found }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// Claude Code takes a long text for a paste together with a Return that comes with it, and does not send it. Two
    /// texts from two commands must not end up in one message either (#405).
    func testSubmittedTextsAndTheirReturnsComeOneByOne() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (ready, typed) = (folder.appendingPathComponent("ready"), folder.appendingPathComponent("typed"))
        // Reads the keys as they come, as Claude Code does, and ends each read with a bar.
        let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: """
            stty raw -echo; echo > '\(ready.path)'
            for _ in 1 2 3 4; do dd bs=4096 count=1 2> /dev/null; printf '|'; done > '\(typed.path)'
            """))
        XCTAssertEqual(content(of: ready, expecting: "\n"), "\n")
        let done = expectation(description: "Return was pressed after both")
        done.expectedFulfillmentCount = 2
        for text in ["fix the build", "run the tests"] { session.submit(text) { done.fulfill() } }
        let expected = "fix the build|\r|run the tests|\r|"
        XCTAssertEqual(content(of: typed, expecting: expected), expected)
        wait(for: [done], timeout: Self.limit)
    }
}
