import XCTest
@testable import UpaaKit

/// Whether a launch's tab is still as it opened, so that the tabs from last time take its place (#422).
final class TerminalSessionBlankTests: XCTestCase {
    override func setUpWithError() throws {
        print("terminals there:", try FileManager.default.contentsOfDirectory(atPath: "/dev").filter { $0.hasPrefix("ttys") }.count)
    }

    private func session(cwd: String? = nil, screen: String = "") throws -> TerminalSession {
        try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: "exec cat", cwd: cwd, screen: Array(screen.utf8)))
    }

    func testOnlyOneStartedAtHomeWithNoScreenIsBlank() throws {
        XCTAssertTrue(try session().isBlank)
        XCTAssertFalse(try session(cwd: "/usr").isBlank)
        XCTAssertFalse(try session(screen: "before\r\n").isBlank)
    }

    func testAnythingTypedOrSentEndsIt() throws {
        let inputs: [(String, (TerminalSession) -> Void)] = [
            ("text", { $0.write("a") }),
            ("a key", { $0.key(code: 0, isRepeat: false, mods: 0, unshifted: 97, text: "a", optionIsAlt: false) }),
            ("a paste", { _ = $0.paste("a", allowUnsafe: true) }),
        ]
        for (name, input) in inputs {
            let session = try session()
            input(session)
            XCTAssertFalse(session.isBlank, name)
        }
    }
}
