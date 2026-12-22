import AppKit
import XCTest
@testable import UpaaKit

/// Escape in a question whose first button is not titled Cancel.
@MainActor
final class NSAlertEscapeTests: XCTestCase {
    func testEscapePressesTheFirstButton() throws {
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
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: alert.window.windowNumber, context: nil,
            characters: NSButton.escapeKey, charactersIgnoringModifiers: NSButton.escapeKey, isARepeat: false, keyCode: 53))
        NSApp.sendEvent(escape)
        wait(for: [answered], timeout: 10)
        XCTAssertEqual(answer, .alertFirstButtonReturn)
    }
}
