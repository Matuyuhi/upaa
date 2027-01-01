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

    func testAWindowKeepsItsButtonsWhenAnotherWindowsChange() throws {
        for isOnScreen in [false, true] {
            let one = try WindowOfNumberedPanes(), other = try WindowOfNumberedPanes()
            defer { for window in [one, other] { window.window.orderOut(nil) } }
            if isOnScreen { for window in [one, other] { window.window.orderFront(nil) } }
            let before = items(of: other)
            one.config = Config(text: "claude = false\nchanges-panel = false\nlinks-panel = false")
            one.tabs.refresh()
            XCTAssertEqual(items(of: other), before, "after the config, on screen: \(isOnScreen)")
            one.tabs.toolbar.lastTabs = 2
            XCTAssertEqual(items(of: other), before, "after the tabs from last time, on screen: \(isOnScreen)")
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

    /// Those in the toolbar and its panel switch, in the tab list, and on the tabs along the top.
    func testTheButtonsTipsNameTheKeysThatTheConfigBinds() throws { // #786
        let window = try WindowOfNumberedPanes(config: "")
        func tips(in view: NSView) -> [String?] { [view.toolTip] + view.subviews.flatMap(tips) }
        for (binds, expected) in [
            ([], ["Split Right (⌘D)", "Changes Panel (⌘J)", "New Claude Tab", "New Tab (⌘T)", "Close Tab (⌥⌘W)"]),
            (["cmd+d=unbind", "cmd+y=new_split:right", "cmd+j=unbind", "cmd+shift+y=new_claude_tab", "cmd+t=unbind",
              "cmd+alt+w=unbind", "cmd+alt+y=close_tab"],
             ["Split Right (⌘Y)", "Changes Panel", "New Claude Tab (⇧⌘Y)", "New Tab", "Close Tab (⌥⌘Y)"]),
        ] as [([String], [String])] {
            window.config = Config(text: binds.map { "keybind = " + $0 }.joined(separator: "\n"))
            window.tabs.showKeys()
            let items = try XCTUnwrap(window.window.toolbar).items
            let shown = (items + items.flatMap { ($0 as? NSToolbarItemGroup)?.subitems ?? [] }).map(\.toolTip)
                + tips(in: try XCTUnwrap(window.window.contentView)) + tips(in: window.tabs.toolbar.tabStrip)
            XCTAssertEqual(expected.filter { !shown.contains($0) }, [], "not shown")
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
