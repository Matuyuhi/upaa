import AppKit
import XCTest
@testable import UpaaKit

/// What a tab's menu does to the tab. What the upaa command may do after a choice in it is in RemoteControlPanesTests.
@MainActor
final class TabMenuTests: XCTestCase {
    func testAColorPickedIsTheTabsUntilItIsCleared() throws {
        let window = try WindowOfNumberedPanes(), tab = window.tabs.tabs[0]
        var changes = 0
        let tabMenu = TabMenu { changes += 1 }
        let menu = NSMenu()
        tabMenu.fill(menu, for: tab)
        let colors = try XCTUnwrap(menu.items.first?.submenu), clear = try XCTUnwrap(colors.items.last)
        XCTAssertFalse(tabMenu.validateMenuItem(clear))
        for (row, picked) in [(1, TabColors(background: .blue)), (0, TabColors(text: .blue, background: .blue))] {
            let swatches = try XCTUnwrap(colors.items[row].view?.subviews.first?.subviews.compactMap { $0 as? NSButton })
            let blue = try XCTUnwrap(swatches.first { $0.toolTip == TabColor.blue.name })
            XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(blue.action), to: blue.target, from: blue))
            XCTAssertEqual(tab.colors, picked)
        }
        XCTAssertTrue(tabMenu.validateMenuItem(clear))
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(clear.action), to: clear.target, from: clear))
        XCTAssertEqual(tab.colors, TabColors())
        XCTAssertEqual(changes, 3)
    }
}
