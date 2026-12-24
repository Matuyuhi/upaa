import AppKit
import XCTest
@testable import UpaaKit

/// Which of a pane's menu items are on.
@MainActor
final class TerminalViewMenuTests: XCTestCase {
    /// #654.
    func testCopyIsOnOnlyWithASelection() throws {
        let window = try WindowOfNumberedPanes()
        let pane = window[1]
        let copy = NSMenuItem(title: "", action: #selector(TerminalView.copy(_:)), keyEquivalent: "")
        XCTAssertFalse(pane.validateMenuItem(copy))
        pane.selectAll(nil)
        XCTAssertTrue(pane.validateMenuItem(copy))
    }
}
