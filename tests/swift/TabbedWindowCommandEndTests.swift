import XCTest
@testable import UpaaKit

/// What a window's tabs keep of the long commands that ended in their panes.
@MainActor
final class TabbedWindowCommandEndTests: XCTestCase {
    private let failed = CommandEnd(typed: "zig build", code: 1, ran: 48)

    /// A window with two panes in its first tab and one in its second, which is selected.
    private func makeWindow(config: String = "claude = false\nnotify-on-command-finish = unfocused") throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(config: config)
        window.tabs.splitRight(nil)
        window.tabs.newTab(nil)
        XCTAssertEqual(window.order, "1+2 3*")
        return window
    }

    private func ends(in window: WindowOfNumberedPanes) -> [CommandEnd?] { window.tabs.tabs.map { $0.ended?.command } }

    func testATabSaysHowACommandEndedUntilItIsSeen() throws {
        let window = try makeWindow()
        var notices: [String] = []
        window.tabs.onNotice = { _, words, _ in notices.append(words) }
        window[1].session.onCommand?(failed)
        XCTAssertEqual(ends(in: window), [failed, nil])
        // The tests are never the active app.
        XCTAssertEqual(notices, [failed.notice])
        window.tabs.seeBell()
        XCTAssertEqual(ends(in: window), [failed, nil], "the other tab was seen")
        window.tabs.showTab(window.item(1))
        window.tabs.seeBell()
        XCTAssertEqual(ends(in: window), [nil, nil])
    }

    func testNothingIsSaidUnlessTheConfigAsksForIt() throws {
        let window = try makeWindow(config: "claude = false")
        window.tabs.onNotice = { _, words, _ in XCTFail(words) }
        window[1].session.onCommand?(failed)
        XCTAssertEqual(ends(in: window), [nil, nil])
    }

    func testOnlyTheNextCommandInTheSamePaneTakesItBack() throws {
        let window = try makeWindow()
        window[1].session.onCommand?(failed)
        window[2].session.onCommand?(nil)
        XCTAssertEqual(ends(in: window), [failed, nil])
        window[1].session.onCommand?(nil)
        XCTAssertEqual(ends(in: window), [nil, nil])
    }

    func testAProgramsLaterNotificationTakesItsPlace() throws {
        let window = try makeWindow()
        window[1].session.onCommand?(failed)
        window[2].session.onNotify?("", "Done")
        XCTAssertEqual(ends(in: window), [nil, nil])
        XCTAssertEqual(window.tabs.tabs.map(\.notice), ["Done", nil])
    }
}
