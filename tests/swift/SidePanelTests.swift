import XCTest
@testable import UpaaKit

/// Which view the right panel has, and in what order its links are.
@MainActor
final class SidePanelTests: XCTestCase {
    func testAViewThatTheConfigTurnsOffGivesWayToTheOther() {
        let panel = SidePanel { Config() }
        for (off, showsLinks) in [
            ([], false), (["links-panel"], false), (["changes-panel"], true), ([], true),
            (["changes-panel", "links-panel"], true), (["links-panel"], false),
        ] as [([String], Bool)] {
            panel.follow(Config(text: off.map { "\($0) = false" }.joined(separator: "\n")))
            XCTAssertEqual(panel.showsLinks, showsLinks, "without \(off)")
            XCTAssertEqual(panel.changes.isHidden, showsLinks)
        }
    }

    func testALinkPrintedInTwoPanesIsListedOnceFromWhenItFirstCame() {
        func link(_ address: String, _ seconds: TimeInterval) -> Link {
            Link(address: address, seen: Date(timeIntervalSince1970: seconds))
        }
        let first = [link("https://a.example", 1), link("https://b.example", 4)]
        let second = [link("https://c.example", 2), link("https://a.example", 5)]
        for printed in [first + second, second + first] {
            XCTAssertEqual(SidePanel.newestFirst(printed), [first[1], second[0], first[0]])
        }
    }
}
