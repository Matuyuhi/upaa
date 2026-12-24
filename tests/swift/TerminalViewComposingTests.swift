import AppKit
import CUpaaCore
import XCTest
@testable import UpaaKit

/// What a pane does while an input method composes in it.
@MainActor
final class TerminalViewComposingTests: XCTestCase {
    func testComposingGoesBackToTheLiveScreenAsTypingDoes() throws { // #651
        // More rows than the pane has.
        let window = try WindowOfNumberedPanes(script: "echo oldest; yes below | head -n 99; printf ready; read _")
        window.window.contentView?.layoutSubtreeIfNeeded()
        let pane = window[1]
        func compose(_ text: String) {
            pane.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        /// The word at the start of the view's first row.
        func first() -> String? {
            let cell = pane.renderer.cellSize, padding = pane.renderer.padding
            let place = NSPoint(x: (CGFloat(padding.horizontal) + CGFloat(cell.width) / 2) / pane.scale,
                                y: pane.bounds.height - (CGFloat(padding.top) + CGFloat(cell.height) / 2) / pane.scale)
            return pane.session.lookUp(at: pane.pointer(UPAA_POINTER_PRESS, at: place, flags: [], time: 0))?.text
        }
        pane.session.scroll(toTop: true)
        XCTAssertEqual(first(), "oldest")
        // An input method that composes nothing leaves the view where it is.
        compose("")
        XCTAssertEqual(first(), "oldest")
        compose("に")
        XCTAssertEqual(first(), "below")
    }
}
