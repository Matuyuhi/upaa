import AppKit
import XCTest
@testable import UpaaKit

/// What VoiceOver and other apps that read the screen get of a pane (#700).
@MainActor
final class PaneTextTests: XCTestCase {
    /// A pane as wide as its window, with its grid.
    private func laidOutPane(running script: String) throws -> (TerminalView, WindowOfNumberedPanes) {
        let window = try WindowOfNumberedPanes(script: script)
        window.window.contentView?.layoutSubtreeIfNeeded()
        window[1].fitGrid()
        return (window[1], window)
    }

    func testAPaneIsReadAsATextAreaWithItsTitleItsTextAndTheCursor() throws {
        let (pane, window) = try laidOutPane(running: "printf '\\033]0;notes\\aone\\nready> '; read _")
        defer { withExtendedLifetime(window) {} }
        let text = pane.paneText
        XCTAssertTrue(text.isAccessibilityElement())
        XCTAssertEqual(text.accessibilityRole(), .textArea)
        XCTAssertEqual(text.accessibilityLabel(), "notes")
        XCTAssertEqual(text.accessibilityValue() as? String, "one\nready> ")
        XCTAssertEqual(text.accessibilitySelectedTextRange(), NSRange(location: 11, length: 0))
        XCTAssertEqual(text.accessibilitySelectedText(), "")
        XCTAssertEqual(text.accessibilityInsertionPointLineNumber(), 1)
        XCTAssertEqual(text.accessibilityString(for: text.accessibilityRange(forLine: 0)), "one\n")
    }

    func testTheSelectedTextIsReadWithItsPlace() throws {
        let (pane, window) = try laidOutPane(running: "printf 'one\\nready'; read _")
        defer { withExtendedLifetime(window) {} }
        let text = pane.paneText
        pane.selectAll(nil)
        XCTAssertEqual(text.accessibilitySelectedText(), "one\nready")
        XCTAssertEqual(text.accessibilityString(for: text.accessibilitySelectedTextRange()), "one\nready")
    }

    /// The cursor is the program's, so asking for a place only takes the selection away.
    func testAnotherAppSelectsText() throws {
        let (pane, window) = try laidOutPane(running: "printf 'one\\nあready'; read _")
        defer { withExtendedLifetime(window) {} }
        let text = pane.paneText
        for (range, selected) in [(1, 2, "ne"), (2, 4, "e\nあr"), (4, 1, "あ")].map({ (NSRange(location: $0, length: $1), $2) }) {
            text.setAccessibilitySelectedTextRange(range)
            XCTAssertEqual(text.accessibilitySelectedText(), selected)
            XCTAssertEqual(text.accessibilitySelectedTextRange(), range)
        }
        text.setAccessibilitySelectedTextRange(NSRange(location: 1, length: 0))
        XCTAssertEqual(text.accessibilitySelectedText(), "")
        XCTAssertEqual(text.accessibilitySelectedTextRange(), NSRange(location: 10, length: 0))
    }

    /// VoiceOver draws its cursor around the place of a character, and asks for the character under the pointer.
    func testACharacterIsFoundWhereItIsOnTheScreen() throws {
        let (pane, window) = try laidOutPane(running: "printf 'aあ\\nready'; read _")
        defer { withExtendedLifetime(window) {} }
        let text = pane.paneText
        for index in [0, 1, 3, 7] {
            let range = NSRange(location: index, length: 1)
            let frame = text.accessibilityFrame(for: range)
            XCTAssertEqual(text.accessibilityRange(for: NSPoint(x: frame.midX, y: frame.midY)), range)
        }
        let narrow = text.accessibilityFrame(for: NSRange(location: 0, length: 1))
        let wide = text.accessibilityFrame(for: NSRange(location: 1, length: 1))
        XCTAssertEqual(wide.width, narrow.width * 2, accuracy: 0.01)
        XCTAssertEqual(wide.minX, narrow.maxX, accuracy: 0.01)
    }

    /// The view has no grid from a new font (Cmd-=) until the pane fits it, a little later.
    func testTheTextIsReadWhileTheFontChanges() throws {
        let (pane, window) = try laidOutPane(running: "printf ready; read _")
        defer { withExtendedLifetime(window) {} }
        pane.fontChanged()
        XCTAssertEqual(pane.paneText.accessibilityValue() as? String, "ready")
    }

    func testNothingIsKeptForVoiceOverWhileItIsOff() throws {
        try XCTSkipIf(NSWorkspace.shared.isVoiceOverEnabled)
        let (pane, window) = try laidOutPane(running: "printf ready; read _")
        defer { withExtendedLifetime(window) {} }
        pane.told = pane.paneText.screen
        pane.tellVoiceOver()
        XCTAssertNil(pane.told)
    }

    func testAPasswordIsNotRead() throws {
        let (pane, window) = try laidOutPane(running: "stty -echo; printf 'ready, password: '; read _; printf thanks; read _")
        defer { withExtendedLifetime(window) {} }
        let text = pane.paneText
        pane.setMarkedText("composed", selectedRange: NSRange(location: 8, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        pane.session.write("secret\r")
        XCTAssertTrue(pane.session.waitForText("thanks"))
        XCTAssertEqual(text.accessibilityValue() as? String, "ready, password: thanks")
    }

    /// The find bar and ssh's questions are over the pane, and VoiceOver does not get to what is in a text area.
    func testWhatIsOverThePaneIsBesideTheTextNotInIt() throws {
        let (pane, window) = try laidOutPane(running: "printf ready; read _")
        defer { withExtendedLifetime(window) {} }
        let button = NSButton(title: "Over it", target: nil, action: nil)
        button.frame = NSRect(x: 40, y: 40, width: 100, height: 30)
        pane.addSubview(button)
        XCTAssertFalse(pane.isAccessibilityElement())
        XCTAssertTrue(pane.accessibilityFocusedUIElement as? PaneText === pane.paneText)
        XCTAssertTrue(pane.accessibilityChildren()?.contains { $0 as? PaneText === pane.paneText } == true)
        XCTAssertNil(pane.paneText.accessibilityChildren()?.first)
        /// Whether the text is what is at a place of the pane.
        func isText(at place: NSPoint) -> Bool {
            pane.accessibilityHitTest(pane.window!.convertPoint(toScreen: pane.convert(place, to: nil))) as? PaneText === pane.paneText
        }
        XCTAssertTrue(isText(at: NSPoint(x: 200, y: 200)))
        XCTAssertFalse(isText(at: NSPoint(x: button.frame.midX, y: button.frame.midY)))
    }
}
