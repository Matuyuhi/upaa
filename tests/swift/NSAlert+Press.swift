import AppKit
import XCTest

extension NSAlert {
    /// Presses a key in the alert while it shows, as the keyboard does.
    func press(_ key: String, keyCode: UInt16) throws {
        NSApp.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode)))
    }
}
