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
        let pane = window[1]
        for text in ["きょうは", "あした"] {
            show(text, in: pane)
            // The Space that no input method takes changes nothing.
            try press(" ", 49, in: pane)
            XCTAssertEqual(pane.markedText.text, text)
            try press("\r", 36, in: pane)
            XCTAssertEqual(pane.markedText.text, "")
        }
        try press("\r", 36, in: pane)
        XCTAssertTrue(pane.session.waitForText("<きょうはあした>"), pane.session.plainText())
    }

    func testEscapeLeavesForgottenTextOut() throws { // #687
        let window = try WindowOfNumberedPanes(script: "printf ready; read text; printf \"<$text>\"; read _")
        let pane = window[1]
        show("きょうは", in: pane)
        try press("\u{1B}", 53, in: pane)
        XCTAssertEqual(pane.markedText.text, "")
        try press("\r", 36, in: pane)
        XCTAssertTrue(pane.session.waitForText("<>"), pane.session.plainText())
    }

    func testForgottenTextIsLeftOutWhileAPasswordIsAsked() throws { // #687
        let window = try WindowOfNumberedPanes(script: "stty -echo; printf ready; read text; printf \"<$text>\"; read _")
        let pane = window[1]
        show("きょうは", in: pane)
        try press("\r", 36, in: pane)
        XCTAssertEqual(pane.markedText.text, "")
        try press("\r", 36, in: pane)
        XCTAssertTrue(pane.session.waitForText("<>"), pane.session.plainText())
    }
}
