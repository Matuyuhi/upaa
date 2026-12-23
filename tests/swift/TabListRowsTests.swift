import XCTest
@testable import UpaaKit

/// Which rows the tab list has, and where one of them can be dragged.
final class TabListRowsTests: XCTestCase {
    private let a = Project(path: "/a/.git", name: "a"), b = Project(path: "/b/.git", name: "b")

    /// Two tabs in a, two in b, of which the last waits, and one outside a repository.
    private func rows(folded: Set<Project?> = []) -> TabListRows {
        let items = (0..<5).map {
            TabList.Item(id: UUID(), title: "\($0)", lead: "", detail: "", dot: nil, waiting: $0 == 3, bell: false, colors: TabColors())
        }
        return TabListRows(items, groups: TabGroups([a, a, b, b, nil], folded: folded).groups)
    }

    /// Each row as a tab's title, or a heading's name and how many tabs it has, with ! when it says that one waits.
    private func words(_ rows: TabListRows) -> String {
        rows.all.map { row in
            switch row {
            case .heading(let heading): "\(heading.name)(\(heading.tabs.count))\(heading.waits ? "!" : "")"
            case .tab(_, let item): item.title
            }
        }.joined(separator: " ")
    }

    func testAProjectPutAwayIsItsHeadingWhichSaysThatATabInItWaits() {
        XCTAssertEqual(words(rows()), "a(2) 0 1 b(2) 2 3 Other(1) 4")
        XCTAssertEqual(words(rows(folded: [b])), "a(2) 0 1 b(2)! Other(1) 4")
        XCTAssertEqual(words(rows(folded: [a, nil])), "a(2) b(2) 2 3 Other(1)")
    }

    func testATabPutAwayIsAtItsHeading() {
        XCTAssertEqual((0..<6).map(rows().row(ofTab:)), [1, 2, 4, 5, 7, nil])
        XCTAssertEqual((0..<6).map(rows(folded: [b]).row(ofTab:)), [1, 2, 3, 3, 5, nil])
    }

    func testATabGoesAmongThoseOfItsProjectAndAProjectAmongTheProjects() {
        let rows = rows()
        XCTAssertEqual(rows.places(for: 1), [1..<2, 2..<3])
        XCTAssertEqual(rows.places(for: 5), [4..<5, 5..<6])
        XCTAssertEqual(rows.places(for: 7), [7..<8])
        XCTAssertEqual(rows.places(for: 3), [0..<3, 3..<6])
        XCTAssertEqual(rows.places(for: 6), [], "the tabs outside a repository stay last")
        // Without headings, among all.
        XCTAssertEqual(TabListRows(rows.all.compactMap { if case .tab(_, let item) = $0 { item } else { nil } }, groups: [])
            .places(for: 2), [0..<1, 1..<2, 2..<3, 3..<4, 4..<5])
    }
}
