import AppKit
import XCTest
@testable import UpaaKit

/// Escape, and Command-period, which means the same on a Mac, in a question whose first button is not titled Cancel.
@MainActor
final class NSAlertEscapeTests: XCTestCase {
    /// Shows a question, presses the key, and returns the answer.
    private func answer(to key: String, _ modifiers: NSEvent.ModifierFlags, keyCode: UInt16) throws -> NSApplication.ModalResponse? {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .titled, backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close() }
        let alert = NSAlert()
        alert.addButton(withTitle: "Don't")
        alert.addButton(withTitle: "Do")
        let release = alert.pressFirstButtonOnEscape()
        defer { release() }
        let answered = expectation(description: "answered")
        var answer: NSApplication.ModalResponse?
        alert.beginSheetModal(for: window) {
            answer = $0
            answered.fulfill()
        }
        NSApp.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: alert.window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode)))
        wait(for: [answered], timeout: 5)
        return answer
    }

    func testEscapePressesTheFirstButton() throws {
        XCTAssertEqual(try answer(to: NSButton.escapeKey, [], keyCode: 53), .alertFirstButtonReturn)
    }

    func testCommandPeriodPressesTheFirstButton() throws {
        XCTAssertEqual(try answer(to: ".", .command, keyCode: 47), .alertFirstButtonReturn)
    }
}
