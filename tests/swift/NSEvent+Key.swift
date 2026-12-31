import AppKit
import XCTest

extension NSEvent {
    /// The press of a key that types the characters. The code tells which key it is, for an input method.
    static func key(_ characters: String, code: UInt16 = 0) throws -> NSEvent {
        try XCTUnwrap(keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}
