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

    /// The row of the project's heading in the tab list.
    private func heading(_ name: String, in window: WindowOfNumberedPanes) throws -> Int {
        try XCTUnwrap((0..<window.list.numberOfRows).first {
            (window.list.view(atColumn: 0, row: $0, makeIfNecessary: true) as? TabListHeadingRow)?.heading.name == name
        }, name)
    }

    /// Clicks the project's heading.
    private func fold(_ name: String, in window: WindowOfNumberedPanes) throws {
        window.list.onPress?(try heading(name, in: window))
        window.list.onClick?()
    }

    /// Where the tabs in the list say that they are: how the second line of each starts.
    private func places(in window: WindowOfNumberedPanes) -> [String?] {
        (0..<window.list.numberOfRows).compactMap { window.list.view(atColumn: 0, row: $0, makeIfNecessary: true) as? TabListRow }
            .map { $0.words.last?.components(separatedBy: " · ")[0] }
    }

    func testTheTabsOfARepositoryAndItsWorktreesComeTogether() async throws {
        let window = try makeWindow("one", "two")
        try await expect(window.order, toBecome: "2 3* 1")
        _ = window.tabs.openTab(after: window[3], in: folder.path("tree"))
        try await expect(window.order, toBecome: "2 4* 3 1")
    }

    func testUnderItsProjectATabSaysItsBranchAsItChanges() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(Array(places(in: window).prefix(3)), toBecome: ["main", "side", "main"])
        try folder.git("checkout", "-q", "-b", "other", in: "two")
        window.tabs.showTab(window.item(1))
        try await expect(Array(places(in: window).prefix(3)), toBecome: ["main", "side", "other"])
    }

    func testTheKeysPassOverAProjectPutAwayUntilOneOfItsTabsIsShown() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(window.order, toBecome: "2 3 4* 1")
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

    func testATabThatOpensInAProjectPutAwayShowsItAgain() async throws {
        let window = try makeWindow("one", "two")
        try await expect(window.order, toBecome: "2 3* 1")
        try fold("one", in: window)
        XCTAssertEqual(places(in: window).count, 2)
        _ = window.tabs.openTab(after: window[3], in: folder.path("one"))
        try await expect(window.order, toBecome: "2 4* 3 1")
        XCTAssertEqual(places(in: window).count, 4)
    }

    func testClosingATabShowsNoneThatIsPutAway() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(window.order, toBecome: "2 3 4* 1")
        window.tabs.showTab(window.item(2))
        try fold("two", in: window)
        window.tabs.close(window[3])
        XCTAssertEqual(window.order, "2 4 1*")
    }

    func testAClosedTabOpensAgainAtItsPlaceInItsProject() async throws {
        let window = try makeWindow("one", "one", "one", "two")
        try await expect(window.order, toBecome: "2 3 4 5* 1")
        window.tabs.close(window[3])
        window.tabs.reopenClosedTab(nil)
        XCTAssertEqual(window.order, "2 6* 4 5 1")

        // Also when the project has moved since then, which stays where it is.
        window.tabs.close(window[2])
        window.list.onMoved?(try heading("one", in: window), 1)
        XCTAssertEqual(window.order, "5 6* 4 1")
        window.tabs.reopenClosedTab(nil)
        XCTAssertEqual(window.order, "5 7* 6 4 1")
    }

    func testTabsFromLastTimeComeBackInTheirProjectsInTheOrderTheyHad() async throws {
        let last = try makeWindow("two", "one")
        try await expect(last.order, toBecome: "2 3* 1")
        let window = try WindowOfNumberedPanes(in: folder.path(""))
        window.tabs.reopenTabs(LastPane.byTab(last.tabs.lastPanes()))
        XCTAssertEqual(window.order, "2* 3 4")
        XCTAssertEqual(try [heading("two", in: window), heading("one", in: window)], [0, 2])
    }

    func testAPressIsForWhatWasPressedThoughTheRowsChangeBeforeItEnds() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(window.order, toBecome: "2 3 4* 1")
        let last = window.list.numberOfRows - 1
        window.list.onPress?(last)
        // With one project left there are no headings, and fewer rows than the one pressed.
        window.tabs.close(window[4])
        XCTAssertEqual(window.list.places?(last), [])
        window.list.onClick?()
        XCTAssertEqual(window.order, "2 3 1*")
    }

    func testATabIsDraggedNoFurtherThanItsProjectGoes() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(window.order, toBecome: "2 3 4* 1")
        let first = try heading("one", in: window) + 1
        window.list.onMoved?(first, 3)
        XCTAssertEqual(window.order, "3 2 4* 1")
    }

    func testWithTheSettingOffTheTabsAreAPlainListInAnyOrder() async throws {
        let window = try makeWindow("one", "tree", "two")
        try await expect(window.order, toBecome: "2 3 4* 1")
        window.config = Config(text: "claude = false\ntabs-by-project = false")
        window.tabs.refresh()
        XCTAssertEqual(window.list.numberOfRows, 4)
        window.drag(row: 0, to: 2)
        XCTAssertEqual(window.order, "3 4* 2 1")
    }
}
