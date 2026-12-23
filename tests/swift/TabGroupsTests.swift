import XCTest
@testable import UpaaKit

/// How the tabs are put together by project. A letter stands for a tab in that project, - for one outside a repository.
final class TabGroupsTests: XCTestCase {
    private func projects(_ letters: String) -> [Project?] {
        letters.map { $0 == "-" ? nil : Project(path: "/\($0)/.git") }
    }

    /// The tabs in the order, as their places before it.
    private func ordered(_ now: String, before: String) -> String {
        TabGroups.order(of: projects(now), before: projects(before)).map(String.init).joined()
    }

    func testEachProjectsTabsComeTogetherAndThoseOutsideLast() {
        for (tabs, order) in [("aba", "021"), ("-ab-a", "14203"), ("ab", "01"), ("ba", "01"), ("abcabc", "031425")] {
            XCTAssertEqual(ordered(tabs, before: tabs), order, tabs)
        }
    }

    func testTabsInOneProjectStayAsTheyAre() {
        for tabs in ["", "a", "aa", "-", "-a", "a-a", "-a-"] {
            XCTAssertEqual(ordered(tabs, before: tabs), tabs.indices.enumerated().map { String($0.offset) }.joined(), tabs)
            XCTAssertTrue(TabGroups(projects(tabs), folded: []).groups.isEmpty, tabs)
        }
    }

    func testATabThatGoesToAnotherProjectIsLastThereAndTheProjectsKeepTheirOrder() {
        for (before, now, order) in [
            ("aabb", "babb", "1230"), ("aabb", "aaba", "0132"), ("aabb-", "aabba", "01423"), ("aabb", "-abb", "1230"),
            // A new project comes after the one the tab was in, or in its place when that has no other tab.
            ("aabb", "acbb", "0123"), ("abb", "cbb", "012"), ("aab", "caa", "120"), ("ab-", "abc", "012"), ("aa", "ca", "10"),
        ] {
            XCTAssertEqual(ordered(now, before: before), order, "\(before) to \(now)")
        }
    }

    func testTheKeysPassOverTabsPutAway() {
        let groups = TabGroups(projects("aabbb-"), folded: [projects("b")[0]])
        XCTAssertEqual(groups.groups.map(\.tabs), [0..<2, 2..<5, 5..<6])
        XCTAssertEqual(groups.groups.map(\.folded), [false, true, false])
        XCTAssertEqual(groups.shown, [0, 1, 5])
        XCTAssertEqual([0, 1, 3, 5].map(groups.next(after:)), [1, 5, 5, 0])
        XCTAssertEqual([0, 1, 3, 5].map(groups.previous(before:)), [5, 0, 1, 1])

        let none = TabGroups(projects("ab"), folded: Set(projects("ab")))
        XCTAssertNil(none.next(after: 0))
        XCTAssertNil(none.previous(before: 0))
    }

    func testAProjectMovesWithItsTabs() {
        let groups = TabGroups(projects("aabcc-"), folded: [])
        let a = projects("a")[0], c = projects("c")[0]
        XCTAssertEqual(groups.order(moving: a, by: 1), [2, 0, 1, 3, 4, 5])
        XCTAssertEqual(groups.order(moving: a, by: 2), [2, 3, 4, 0, 1, 5])
        XCTAssertEqual(groups.order(moving: c, by: -2), [3, 4, 0, 1, 2, 5])
        // Its tabs closed while it was dragged, or those of all others but one.
        XCTAssertEqual(groups.order(moving: projects("d")[0], by: 1), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(TabGroups(projects("aa-"), folded: [a]).order(moving: a, by: 1), [0, 1, 2])
    }
}
