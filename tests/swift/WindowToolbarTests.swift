import AppKit
import XCTest
@testable import UpaaKit

/// Which buttons a window's toolbar has, and the room that they leave.
@MainActor
final class WindowToolbarTests: XCTestCase {
    private func items(of window: WindowOfNumberedPanes) -> [NSToolbarItem.Identifier] {
        window.window.toolbar?.items.map(\.itemIdentifier) ?? []
    }

    func testTheRightPanelsButtonsAreThoseOfTheViewsThatTheConfigLeavesOn() throws {
        let window = try WindowOfNumberedPanes()
        let edge = WindowToolbar.panelEdge, both = WindowToolbar.panelSwitch, button = WindowToolbar.panelButton
        for (off, expected) in [
            ([], [edge, both, button]), (["links-panel"], [edge, button]), (["changes-panel", "links-panel"], []),
            (["changes-panel"], [edge, button]), ([], [edge, both, button]),
        ] as [([String], [NSToolbarItem.Identifier])] {
            window.config = Config(text: (["claude"] + off).map { "\($0) = false" }.joined(separator: "\n"))
            window.tabs.refresh()
            let find = try XCTUnwrap(items(of: window).firstIndex(of: WindowToolbar.findButton))
            XCTAssertEqual(Array(items(of: window)[(find + 1)...]), expected, "without \(off)")
        }
    }

    func testTheButtonsForAnUpdateAndTheLastTabsAreAfterTheHeaderWhileThereAreAny() throws {
        let window = try WindowOfNumberedPanes(), toolbar = window.tabs.toolbar
        let steps: [(change: () -> Void, expected: [NSToolbarItem.Identifier])] = [
            ({}, []),
            ({ toolbar.lastTabs = 2 }, [WindowToolbar.lastTabsButton]),
            ({ toolbar.update.tag = "v2.0.0" }, [WindowToolbar.lastTabsButton, WindowToolbar.updateButton]),
            ({ toolbar.lastTabs = 0 }, [WindowToolbar.updateButton]),
            ({ toolbar.update.hideNotice() }, []),
        ]
        for (step, (change, expected)) in steps.enumerated() {
            change()
            let start = items(of: window).prefix { $0 != .flexibleSpace }
            XCTAssertEqual(Array(start), [WindowToolbar.tabsEdge, WindowToolbar.headerItem] + expected, "step \(step)")
        }
    }

    /// Those in the toolbar and in the tab list.
    func testTheButtonsTipsNameTheKeysThatTheConfigBinds() throws { // #786
        let window = try WindowOfNumberedPanes()
        func tips(in view: NSView) -> [String] { [view.toolTip].compactMap { $0 } + view.subviews.flatMap(tips) }
        for (binds, split, newTab) in [
            ([], "Split Right (⌘D)", "New Tab (⌘T)"),
            (["cmd+d=unbind", "cmd+y=new_split:right", "cmd+t=unbind"], "Split Right (⌘Y)", "New Tab"),
        ] as [([String], String, String)] {
            window.config = Config(text: (["claude = false"] + binds.map { "keybind = " + $0 }).joined(separator: "\n"))
            window.tabs.showKeys()
            let item = window.window.toolbar?.items.first { $0.itemIdentifier == WindowToolbar.splitRight }
            XCTAssertEqual(item?.toolTip, split)
            XCTAssertTrue(tips(in: try XCTUnwrap(window.window.contentView)).contains(newTab), newTab)
        }
    }

    func testTheButtonsLeaveTheRoomThatTheyDoNotTakeOverTheTerminal() {
        let button = [WindowToolbar.splitRight], all = button + [WindowToolbar.panelSwitch, WindowToolbar.panelButton]
        let room = WindowToolbar.room(in: 1000, beside: all, panelIsOpen: false)
        let more = WindowToolbar.room(in: 1000, beside: button, panelIsOpen: false)
        XCTAssertGreaterThan(more.header, room.header)
        XCTAssertGreaterThan(more.tabs, room.tabs)
        XCTAssertTrue(WindowToolbar.room(in: 1000, beside: all, panelIsOpen: true) == more, "the right panel's are over it")
        XCTAssertTrue(WindowToolbar.room(in: 100, beside: all, panelIsOpen: false) == (0, 0), "too narrow")
    }
}
