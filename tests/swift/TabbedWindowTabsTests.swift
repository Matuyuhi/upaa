import XCTest
@testable import UpaaKit

/// Opening, closing and going through a window's tabs.
@MainActor
final class TabbedWindowTabsTests: XCTestCase {
    /// A window with so many tabs, and the one with the number selected.
    private func makeWindow(tabs count: Int, selected: Int) throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes()
        for _ in 1..<count { window.tabs.newTab(nil) }
        window.tabs.showTab(window.item(selected))
        return window
    }

    func testANewTabOpensAfterTheSelectedOneInItsFolder() throws {
        let window = try makeWindow(tabs: 2, selected: 1)
        XCTAssertEqual(window.order, "1* 2")
        XCTAssertTrue(try window.tabs.openTab(after: window[1], in: "/usr") === window[3])
        XCTAssertEqual(window.order, "1 3* 2")
        window.tabs.newTab(nil)
        XCTAssertEqual(window.order, "1 3 4* 2")
        XCTAssertEqual(window.folders[3], "/usr")
    }

    func testClosingATabShowsTheOneAfterItOrTheLastOne() throws {
        for (selected, closed, order) in [(2, 2, "1 3*"), (3, 3, "1 2*"), (1, 1, "2* 3"),
                                          // Another tab than the one that shows, which stays.
                                          (3, 1, "2 3*"), (1, 3, "1* 2"), (2, 1, "2* 3")] {
            let window = try makeWindow(tabs: 3, selected: selected)
            window.tabs.close(window[closed])
            XCTAssertEqual(window.order, order, "\(closed) closed, \(selected) selected")
        }
    }

    func testTheTabsGoAround() throws {
        let window = try makeWindow(tabs: 3, selected: 3)
        window.tabs.showNextTab(nil)
        XCTAssertEqual(window.order, "1* 2 3")
        window.tabs.showPreviousTab(nil)
        XCTAssertEqual(window.order, "1 2 3*")
        window.tabs.showPreviousTab(nil)
        XCTAssertEqual(window.order, "1 2* 3")
    }

    func testATabsNumberShowsItAndNineTheLast() throws {
        let window = try makeWindow(tabs: 3, selected: 1)
        window.tabs.showTab(window.item(9))
        XCTAssertEqual(window.order, "1 2 3*")
        window.tabs.showTab(window.item(2))
        XCTAssertEqual(window.order, "1 2* 3")
        // There is no fourth tab.
        window.tabs.showTab(window.item(4))
        XCTAssertEqual(window.order, "1 2* 3")
    }

    /// But not when the upaa command asked for it, whose answer says so (#586).
    func testTheUserIsToldWhyNoPaneOpens() throws {
        let window = try WindowOfNumberedPanes()
        window.most = 1
        window.tabs.newTab(nil)
        window.tabs.splitRight(nil)
        window.tabs.splitDown(nil)
        let told = ["Could not open a new tab: noTerminals", "Could not split the pane: noTerminals", "Could not split the pane: noTerminals"]
        XCTAssertEqual(window.failures, told)
        XCTAssertThrowsError(try window.tabs.openTab(after: window[1]))
        XCTAssertThrowsError(try window.tabs.split(window[1], vertical: true))
        XCTAssertEqual(window.failures, told)
        XCTAssertEqual(window.order, "1*")
    }

    func testATabMovedLeavesTheOneThatShowsSelected() throws {
        let window = try makeWindow(tabs: 3, selected: 2)
        for (from, to, order) in [(0, 2, "2* 3 1"), (0, 2, "3 1 2*"), (1, 0, "1 3 2*")] {
            window.drag(row: from, to: to)
            XCTAssertEqual(window.order, order, "\(from) to \(to)")
        }
    }

    func testAClosedTabOpensAgainAtItsPlaceAndInItsFolder() throws {
        let window = try WindowOfNumberedPanes()
        _ = try window.tabs.openTab(after: window[1], in: "/usr")
        _ = try window.tabs.openTab(after: window[2], in: "/bin")
        window.tabs.close(window[2])
        window.tabs.close(window[1])
        XCTAssertEqual(window.order, "3*")
        // The last closed comes first.
        window.tabs.reopenClosedTab(nil)
        XCTAssertEqual(window.order, "4* 3")
        window.tabs.reopenClosedTab(nil)
        XCTAssertEqual(window.order, "4 5* 3")
        XCTAssertEqual(window.folders[4], "/usr")
        // There is no other.
        window.tabs.reopenClosedTab(nil)
        XCTAssertEqual(window.order, "4 5* 3")
    }

    func testTheLastTabClosesTheWindow() throws {
        // Closing the window keeps its place, in the defaults of the test runner, not upaa's.
        let place = "NSWindow Frame \(TabbedWindow.frameName)", before = UserDefaults.standard.string(forKey: place)
        defer { UserDefaults.standard.set(before, forKey: place) }
        let window = try makeWindow(tabs: 2, selected: 1)
        var closed = 0
        window.tabs.onClose = { closed += 1 }
        window.tabs.close(window[1])
        XCTAssertEqual(closed, 0)
        window.tabs.close(window[2])
        XCTAssertEqual(closed, 1)
    }
}
