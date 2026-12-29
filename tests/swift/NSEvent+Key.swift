import AppKit
import XCTest

extension NSEvent {
    /// The press of a key that types the characters.
    static func key(_ characters: String) throws -> NSEvent {
        try XCTUnwrap(keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }
}
