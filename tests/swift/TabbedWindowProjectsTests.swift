import XCTest
@testable import UpaaKit

/// A window's tabs in more than one git repository.
@MainActor
final class TabbedWindowProjectsTests: XCTestCase {
    private var folder: GitFolder!

    override func setUp() async throws {
        folder = try GitFolder()
        for name in ["one", "two"] { try folder.repository(name) }
        try folder.git("worktree", "add", "-q", "-b", "side", folder.path("tree"), in: "one")
    }

    override func tearDown() async throws { try folder.remove() }

    /// A window with a tab outside a repository, then one in each folder.
    private func makeWindow(_ folders: String...) throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(in: folder.path(""))
        for (index, name) in folders.enumerated() { _ = window.tabs.openTab(after: window[index + 1], in: folder.path(name)) }
        return window
    }

    /// Clicks the project's heading in the tab list.
    private func fold(_ name: String, in window: WindowOfNumberedPanes) throws {
        var views = [window.window.contentView].compactMap { $0 }, list: TabListTable?
        while list == nil, let view = views.popLast() {
            list = view as? TabListTable
            views += view.subviews
        }
        let table = try XCTUnwrap(list)
        let row = (0..<table.numberOfRows).first {
            (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? TabListHeadingRow)?.heading.name == name
        }
        table.onClick?(try XCTUnwrap(row, name))
    }

    func testTheTabsOfARepositoryAndItsWorktreesComeTogether() async throws {
        let window = try makeWindow("one", "two")
        try await window.wait(for: "2 3* 1")
        _ = window.tabs.openTab(after: window[3], in: folder.path("tree"))
        try await window.wait(for: "2 4* 3 1")
    }

    func testTheKeysPassOverAProjectPutAwayUntilOneOfItsTabsIsShown() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await window.wait(for: "2 3 4* 1")
        try fold("one", in: window)
        XCTAssertEqual(window.order, "2 3 4* 1")
        window.tabs.showNextTab(nil)
        XCTAssertEqual(window.order, "2 3 4 1*")
        window.tabs.showNextTab(nil)
        XCTAssertEqual(window.order, "2 3 4* 1")
        window.tabs.showTab(window.item(2))
        XCTAssertEqual(window.order, "2 3 4 1*")

        XCTAssertNotNil(window.tabs.split(window[3], vertical: true))
        window.tabs.showTab(window.item(1))
        XCTAssertEqual(window.order, "2* 3+5 4 1")
    }

    func testClosingATabShowsNoneThatIsPutAway() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await window.wait(for: "2 3 4* 1")
        window.tabs.showTab(window.item(2))
        try fold("two", in: window)
        window.tabs.close(window[3])
        XCTAssertEqual(window.order, "2 4 1*")
    }
}
