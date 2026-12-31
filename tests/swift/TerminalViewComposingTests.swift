import AppKit
import CUpaaCore
import XCTest
@testable import UpaaKit

/// What a pane does while an input method composes in it.
@MainActor
final class TerminalViewComposingTests: XCTestCase {
    /// Shows text as composed. No input method has it, as when macOS's Japanese input forgets it.
    private func show(_ text: String, in pane: TerminalView) {
        pane.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func press(_ characters: String, _ code: UInt16, in pane: TerminalView) throws {
        pane.keyDown(with: try .key(characters, code: code))
    }

    func testComposingGoesBackToTheLiveScreenAsTypingDoes() throws { // #651
        // More rows than the pane has.
        let window = try WindowOfNumberedPanes(script: "echo oldest; yes below | head -n 99; printf ready; read _")
        window.window.contentView?.layoutSubtreeIfNeeded()
        let pane = window[1]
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
        show("", in: pane)
        XCTAssertEqual(first(), "oldest")
        show("に", in: pane)
        XCTAssertEqual(first(), "below")
    }

    func testReturnEntersForgottenTextOnceAndIsNotSent() throws { // #687
        let window = try WindowOfNumberedPanes(script: "printf ready; read text; printf \"<$text>\"; read _")
        // With Return, and with the keypad's Enter.
        for (text, key, code) in [("きょうは", "\r", UInt16(36)), ("あした", "\u{03}", 76)] {
            show(text, in: window[1])
            try press(key, code, in: window[1])
            XCTAssertEqual(window[1].markedText.text, "")
        }
        try press("\r", 36, in: window[1])
        XCTAssertTrue(window[1].session.waitForText("<きょうはあした>"), window[1].session.plainText())
    }

    func testASpaceThatTheInputMethodDoesNotTakeLeavesTheText() throws { // #687
        let window = try WindowOfNumberedPanes()
        let pane = window[1]
        show("きょうは", in: pane)
        // As macOS does with its Japanese input: with only a keyboard layout, it takes the text away itself.
        pane.composition.begin(CompositionKey(own: " ", isLetter: true, asked: 0, wasMarked: true))
        pane.insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(pane.markedText.text, "きょうは")
        pane.insertText("今日は", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(pane.markedText.text, "")
    }

    func testEscapeLeavesForgottenTextOut() throws { // #687
        let window = try WindowOfNumberedPanes(script: "printf ready; read text; printf \"<$text>\"; read _")
        show("きょうは", in: window[1])
        try press("\u{1B}", 53, in: window[1])
        XCTAssertEqual(window[1].markedText.text, "")
        try press("\r", 36, in: window[1])
        XCTAssertTrue(window[1].session.waitForText("<>"), window[1].session.plainText())
    }

    func testForgottenTextIsLeftOutWhileAPasswordIsAsked() throws { // #687
        let window = try WindowOfNumberedPanes(script: "stty -echo; printf ready; read text; printf \"<$text>\"; read _")
        show("きょうは", in: window[1])
        try press("\r", 36, in: window[1])
        XCTAssertEqual(window[1].markedText.text, "")
        // That Return was not sent either.
        try press("a", 0, in: window[1])
        try press("\r", 36, in: window[1])
        XCTAssertTrue(window[1].session.waitForText("<a>"), window[1].session.plainText())
    }
}
