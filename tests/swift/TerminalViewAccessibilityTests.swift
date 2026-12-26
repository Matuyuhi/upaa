import AppKit
import XCTest
@testable import UpaaKit

/// What VoiceOver and other apps that read the screen get of a pane (#700).
@MainActor
final class TerminalViewAccessibilityTests: XCTestCase {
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
        XCTAssertTrue(pane.isAccessibilityElement())
        XCTAssertEqual(pane.accessibilityRole(), .textArea)
        XCTAssertEqual(pane.accessibilityLabel(), "notes")
        XCTAssertEqual(pane.accessibilityValue() as? String, "one\nready> ")
        XCTAssertEqual(pane.accessibilitySelectedTextRange(), NSRange(location: 11, length: 0))
        XCTAssertEqual(pane.accessibilitySelectedText(), "")
        XCTAssertEqual(pane.accessibilityInsertionPointLineNumber(), 1)
        XCTAssertEqual(pane.accessibilityString(for: pane.accessibilityRange(forLine: 0)), "one\n")
    }

    func testTheSelectedTextIsReadWithItsPlace() throws {
        let (pane, window) = try laidOutPane(running: "printf 'one\\nready'; read _")
        defer { withExtendedLifetime(window) {} }
        pane.selectAll(nil)
        XCTAssertEqual(pane.accessibilitySelectedText(), "one\nready")
        XCTAssertEqual(pane.accessibilityString(for: pane.accessibilitySelectedTextRange()), "one\nready")
    }

    /// VoiceOver draws its cursor around the place of a character, and asks for the character under the pointer.
    func testACharacterIsFoundWhereItIsOnTheScreen() throws {
        let (pane, window) = try laidOutPane(running: "printf 'aあ\\nready'; read _")
        defer { withExtendedLifetime(window) {} }
        for index in [0, 1, 3, 7] {
            let range = NSRange(location: index, length: 1)
            let frame = pane.accessibilityFrame(for: range)
            XCTAssertEqual(pane.accessibilityRange(for: NSPoint(x: frame.midX, y: frame.midY)), range)
        }
        let narrow = pane.accessibilityFrame(for: NSRange(location: 0, length: 1))
        let wide = pane.accessibilityFrame(for: NSRange(location: 1, length: 1))
        XCTAssertEqual(wide.width, narrow.width * 2, accuracy: 0.01)
        XCTAssertEqual(wide.minX, narrow.maxX, accuracy: 0.01)
    }

    func testAPasswordIsNotRead() throws {
        let (pane, window) = try laidOutPane(running: "stty -echo; printf 'ready, password: '; read _; printf thanks; read _")
        defer { withExtendedLifetime(window) {} }
        pane.setMarkedText("composed", selectedRange: NSRange(location: 8, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        pane.session.write("secret\r")
        XCTAssertTrue(pane.session.waitForText("thanks"))
        XCTAssertEqual(pane.accessibilityValue() as? String, "ready, password: thanks")
    }
}
