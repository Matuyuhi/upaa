import AppKit
import XCTest
@testable import UpaaKit

/// Where what is typed goes, with a find bar open and while another tab or pane closes, which it does by itself once its
/// shell ends.
@MainActor
final class TabbedWindowKeyboardTests: XCTestCase {
    /// Types into the text field with the keyboard. In a pane it goes nowhere.
    private func type(_ text: String, in window: WindowOfNumberedPanes) {
        (window.window.firstResponder as? NSTextView)?
            .insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func testWhatIsTypedToFindGoesOnAsAnotherTabOrPaneCloses() throws { // #782
        for (name, open) in [
            ("a tab", { $0.newTab(nil) }), ("the only other pane", { $0.splitRight(nil) }),
            ("one of two other panes", {
                $0.splitRight(nil)
                $0.splitDown(nil)
            }),
            ("the only other pane, behind the zoomed one", {
                $0.splitRight(nil)
                $0.window.makeFirstResponder($0.panes.first?.pane)
                $0.toggleZoom(nil)
            }),
        ] as [(String, (TabbedWindow) -> Void)] {
            let window = try WindowOfNumberedPanes()
            open(window.tabs)
            window.tabs.showTab(window.item(1))
            window.window.makeFirstResponder(window[1])
            window[1].showFindBar(nil)
            type("ab", in: window)
            window.tabs.close(try XCTUnwrap(window.tabs.panes.last?.pane))
            type("c", in: window)
            XCTAssertEqual(window[1].findBar?.field.stringValue, "abc", name)
        }
    }

    /// Not even for a moment, which would end what an input method is composing in it.
    func testThePaneLeftInASplitKeepsTheKeyboardAsTheOtherCloses() throws {
        let window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        window.window.makeFirstResponder(window[1])
        XCTAssertEqual(window.order, "1*+2")
        var times = 0
        let follow = window[1].onFocus
        window[1].onFocus = {
            follow?()
            times += 1
        }
        window.tabs.close(window[2])
        XCTAssertEqual(window.order, "1*")
        XCTAssertEqual(times, 0, "it got the keyboard back")
    }

    /// The selected pane is the one that Cmd-W closes and that the header names.
    func testThePaneIsSelectedWhoseFindBarGetsTheKeyboard() throws { // #783
        let window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        window[2].showFindBar(nil)
        window.window.makeFirstResponder(window[1])
        XCTAssertEqual(window.order, "1*+2")
        window.window.makeFirstResponder(window[2].findBar?.field)
        XCTAssertTrue(window.tabs.tabs[0].focus === window[2])
        XCTAssertEqual(window[1].alphaValue, Chrome.inactivePaneAlpha)
        XCTAssertEqual(window[2].alphaValue, 1)
    }
}
