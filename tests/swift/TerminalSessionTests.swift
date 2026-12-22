import XCTest
@testable import UpaaKit

/// What the app reads from a session.
final class TerminalSessionTests: XCTestCase {
    func testATitleDoesNotChangeTheDirectionOfTheTextAroundIt() throws {
        // "a", U+202E (right to left from here on), "b".
        let session = try XCTUnwrap(TerminalSession(
            cols: 80, rows: 24, command: #"printf '\033]2;a\342\200\256b\007'; exec sleep 600"#))
        let titled = expectation(for: NSPredicate { _, _ in session.title != nil }, evaluatedWith: nil)
        wait(for: [titled], timeout: 10)
        XCTAssertEqual(session.title, "ab")
    }
}
