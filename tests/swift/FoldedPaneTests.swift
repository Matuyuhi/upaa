import XCTest
@testable import UpaaKit

/// What the chip of a folded pane calls it (#815).
final class FoldedPaneTests: XCTestCase {
    /// The mark turns while it works, and the chip would be made again each time.
    func testAClaudeCodeIsCalledByItsTitleWithoutTheMarkBeforeIt() {
        for (title, name) in [
            ("✳ Fix the tests", "Fix the tests"), ("⠂ Fix the tests", "Fix the tests"), ("⠐ テストを直す", "テストを直す"),
            ("Fix the tests", "Fix the tests"), ("2 fixes", "2 fixes"), ("/review", "/review"), (nil, "Claude Code"),
        ] as [(String?, String)] {
            XCTAssertEqual(FoldedPane.name(ofClaude: title), name)
        }
    }
}
