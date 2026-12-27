import XCTest
@testable import UpaaKit

/// A window's tabs in more than one git repository.
@MainActor
final class TabbedWindowProjectsTests: XCTestCase {
    private var folder: GitFolder!

    override func setUp() async throws {
        folder = try GitFolder()
        // Without a commit, which the tabs do not read: each git that runs takes time.
        for name in ["one", "two"] { try folder.git("init", "-q", "-b", "main", name, in: "") }
        try folder.git("worktree", "add", "-q", "--orphan", "-b", "side", folder.path("tree"), in: "one")
    }

    override func tearDown() async throws { try folder.remove() }

    /// A window with a tab outside a repository, then one in each folder.
    private func makeWindow(_ folders: String...) throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(in: folder.path(""))
        for (index, name) in folders.enumerated() { _ = try window.tabs.openTab(after: window[index + 1], in: folder.path(name)) }
        return window
    }

    /// Waits until the tabs are in the order (WindowOfNumberedPanes.order).
    private func wait(for order: String, in window: WindowOfNumberedPanes) {
        wait(for: "order \(order)") { window.order == order }
        XCTAssertEqual(window.order, order)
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

    /// The middle of the row in the window.
    private func middle(of row: Int, in window: WindowOfNumberedPanes) -> NSPoint {
        let place = window.list.rect(ofRow: row), point = NSPoint(x: place.midX, y: place.midY)
        XCTAssertEqual(window.list.row(at: point), row)
        return window.list.convert(point, to: nil)
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                         eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Where the tabs in the list say that they are: how the second line of each starts.
    private func places(in window: WindowOfNumberedPanes) -> [String?] {
        (0..<window.list.numberOfRows).compactMap { window.list.view(atColumn: 0, row: $0, makeIfNecessary: true) as? TabListRow }
            .map { $0.words.last?.components(separatedBy: " · ")[0] }
    }

    func testTheTabsOfARepositoryAndItsWorktreesComeTogether() throws {
        let window = try makeWindow("one", "two")
        wait(for: "2 3* 1", in: window)
        _ = try window.tabs.openTab(after: window[3], in: folder.path("tree"))
        wait(for: "2 4* 3 1", in: window)
    }

    func testUnderItsProjectATabSaysItsBranchAsItChanges() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "branches main, side, main") { places(in: window).prefix(3) == ["main", "side", "main"] }
        try folder.git("checkout", "-q", "-b", "other", in: "two")
        window.tabs.showTab(window.item(1))
        wait(for: "branches main, side, other") { places(in: window).prefix(3) == ["main", "side", "other"] }
    }

    func testTheKeysPassOverAProjectPutAwayUntilOneOfItsTabsIsShown() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "2 3 4* 1", in: window)
        try fold("one", in: window)
        XCTAssertEqual(window.order, "2 3 4* 1")
        window.tabs.showNextTab(nil)
        XCTAssertEqual(window.order, "2 3 4 1*")
        window.tabs.showNextTab(nil)
        XCTAssertEqual(window.order, "2 3 4* 1")
        window.tabs.showTab(window.item(2))
        XCTAssertEqual(window.order, "2 3 4 1*")

        _ = try window.tabs.split(window[3], vertical: true)
        window.tabs.showTab(window.item(1))
        XCTAssertEqual(window.order, "2* 3+5 4 1")
    }

    func testATabThatOpensInAProjectPutAwayShowsItAgain() throws {
        let window = try makeWindow("one", "two")
        wait(for: "2 3* 1", in: window)
        try fold("one", in: window)
        XCTAssertEqual(places(in: window).count, 2)
        _ = try window.tabs.openTab(after: window[3], in: folder.path("one"))
        wait(for: "2 4* 3 1", in: window)
        XCTAssertEqual(places(in: window).count, 4)
    }

    func testClosingATabShowsNoneThatIsPutAway() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "2 3 4* 1", in: window)
        window.tabs.showTab(window.item(2))
        try fold("two", in: window)
        window.tabs.close(window[3])
        XCTAssertEqual(window.order, "2 4 1*")
    }

    func testAClosedTabOpensAgainAtItsPlaceInItsProject() throws {
        let window = try makeWindow("one", "one", "one", "two")
        wait(for: "2 3 4 5* 1", in: window)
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

    func testTabsFromLastTimeComeBackInTheirProjectsInTheOrderTheyHad() throws {
        let last = try makeWindow("two", "one")
        wait(for: "2 3* 1", in: last)
        let window = try WindowOfNumberedPanes()
        window.tabs.reopenTabs(LastPane.byTab(last.tabs.lastPanes()))
        XCTAssertEqual(window.order, "2 3* 4")
        XCTAssertEqual(try [heading("two", in: window), heading("one", in: window)], [0, 2])
    }

    func testAPressIsForWhatWasPressedThoughTheRowsChangeBeforeItEnds() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "2 3 4* 1", in: window)
        let last = window.list.numberOfRows - 1
        window.list.onPress?(last)
        // With one project left there are no headings, and fewer rows than the one pressed.
        window.tabs.close(window[4])
        XCTAssertEqual(window.list.places?(last), [])
        window.list.onClick?()
        XCTAssertEqual(window.order, "2 3 1*")
    }

    func testAHeadingPutsItsTabsAwayWhenThePointerIsStillOnItAtTheEnd() throws {
        let window = try makeWindow("one", "two")
        wait(for: "2 3* 1", in: window)
        window.window.layoutIfNeeded()
        let list = window.list, one = try heading("one", in: window), other = try heading("Other", in: window)
        // Other stays last, so a drag does not move it.
        for (end, rows) in [(one, 6), (other, 5)] {
            list.mouseDown(with: try event(.leftMouseDown, at: middle(of: other, in: window)))
            list.mouseDragged(with: try event(.leftMouseDragged, at: middle(of: end, in: window)))
            list.mouseUp(with: try event(.leftMouseUp, at: middle(of: end, in: window)))
            XCTAssertEqual(list.numberOfRows, rows)
        }
        XCTAssertEqual(list.delegate?.tableView?(list, shouldSelectRow: one), false)
    }

    /// The moves of the pointer while upaa was busy come as one.
    func testAHeadingGoesWhereItIsDraggedInHoweverManyMovesThePointerComes() throws { // #717
        let window = try makeWindow("one", "two")
        wait(for: "2 3* 1", in: window)
        window.window.layoutIfNeeded()
        for (moves, name, order) in [(10, "two", "3* 2 1"), (1, "one", "2 3* 1")] {
            let start = middle(of: try heading(name, in: window), in: window), end = middle(of: 0, in: window)
            window.list.mouseDown(with: try event(.leftMouseDown, at: start))
            for move in 1...moves {
                let y = start.y + (end.y - start.y) * CGFloat(move) / CGFloat(moves)
                window.list.mouseDragged(with: try event(.leftMouseDragged, at: NSPoint(x: start.x, y: y)))
            }
            window.list.mouseUp(with: try event(.leftMouseUp, at: end))
            wait(for: order, in: window)
        }
    }

    func testATabIsDraggedNoFurtherThanItsProjectGoes() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "2 3 4* 1", in: window)
        let first = try heading("one", in: window) + 1
        window.list.onMoved?(first, 3)
        XCTAssertEqual(window.order, "3 2 4* 1")
    }

    func testWithTheSettingOffTheTabsAreAPlainListInAnyOrder() throws {
        let window = try makeWindow("one", "tree", "two")
        wait(for: "2 3 4* 1", in: window)
        window.config = Config(text: "claude = false\ntabs-by-project = false")
        window.tabs.refresh()
        XCTAssertEqual(window.list.numberOfRows, 4)
        window.drag(row: 0, to: 2)
        XCTAssertEqual(window.order, "3 4* 2 1")
    }
}
