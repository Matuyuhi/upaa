import AppKit
import XCTest
@testable import UpaaKit

/// What a tab's row in the tab list shows when it has no room for all of it.
@MainActor
final class TabListTests: XCTestCase {
    func testWhatIsCutShortInARowShowsWholeUnderThePointer() throws {
        let title = "Fix the login of the client portal on the web", lead = "Claude is working · "
        let place = "~/work/client-portal/apps/web/login"
        let list = TabList(config: { Config() })
        list.show([TabList.Item(id: UUID(), title: title, lead: lead, detail: place, waiting: false, bell: false, colors: TabColors())],
                  groups: [], selected: 0)
        for (width, cut) in [(CGFloat(250), [title, place]), (2000, [])] {
            let row = try XCTUnwrap(list.tableView(NSTableView(), viewFor: nil, row: 0))
            row.frame = NSRect(x: 0, y: 0, width: width, height: 44)
            row.layoutSubtreeIfNeeded()
            for text in [title, lead, place] {
                XCTAssertEqual(try row.label(text).expandsUnderThePointer, cut.contains(text), "\(text) in \(width)")
            }
        }
    }
}
