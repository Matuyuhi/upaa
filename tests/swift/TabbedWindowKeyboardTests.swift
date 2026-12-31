import AppKit
import XCTest
@testable import UpaaKit

/// Where what is typed goes while another tab or pane closes, which it does by itself once its shell ends.
@MainActor
final class TabbedWindowKeyboardTests: XCTestCase {
    /// Types into the text field with the keyboard. In a pane it goes nowhere.
    private func type(_ text: String, in window: WindowOfNumberedPanes) {
        (window.window.firstResponder as? NSTextView)?
            .insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func testWhatIsTypedToFindGoesOnAsAnotherTabOrPaneCloses() throws {
        for (name, open) in [
            ("a tab", { $0.newTab(nil) }), ("the only other pane", { $0.splitRight(nil) }),
            ("one of two other panes", {
                $0.splitRight(nil)
                $0.splitDown(nil)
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
}
