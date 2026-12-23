import XCTest
@testable import UpaaKit

/// What the tab list's second line says of a tab. | stands between its two parts.
final class TabDetailTests: XCTestCase {
    private func line(_ detail: TabDetail) -> String { "\(detail.lead)|\(detail.rest)" }

    func testWithoutClaudeCodeItIsThePlaceAndTheProgram() {
        for (place, program, expected) in [
            ("~/a", "vim", "|~/a · vim"), ("", "vim", "|vim"), ("~/a", "", "|~/a"), ("", "", "|"),
        ] {
            XCTAssertEqual(line(TabDetail(place: place, program: program, claude: nil, need: nil)), expected)
        }
    }

    func testWhatClaudeCodeDoesComesBeforeThePlaceAndTakesTheProgramsPlace() {
        for (place, claude, need, expected) in [
            ("~/a", .working, nil, "Claude is working · |~/a"), ("", .working, nil, "Claude is working|"),
            ("~/a", .idle, nil, "Claude · |~/a"), ("~/a", .asking, nil, "Claude is waiting · |~/a"),
            ("~/a", .asking, .permission, "Claude wants permission · |~/a"),
        ] as [(String, ClaudeStatus, ClaudeReport.Need?, String)] {
            XCTAssertEqual(line(TabDetail(place: place, program: "claude", claude: claude, need: need)), expected)
        }
    }

    func testATabThatOpensLaterSaysSoWithItsFolder() {
        XCTAssertEqual(line(TabDetail(openingIn: NSHomeDirectory() + "/a")), "Opens soon · |~/a")
    }
}
