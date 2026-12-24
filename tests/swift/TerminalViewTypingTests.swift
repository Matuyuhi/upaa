import AppKit
import CUpaaCore
import XCTest
@testable import UpaaKit

/// What a key press becomes before it goes to the shell.
@MainActor
final class TerminalViewTypingTests: XCTestCase {
    private func press(_ key: NSEvent.SpecialKey, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        let characters = String(Character(key.unicodeScalar))
        return try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }

    func testKeysThatMoveByWordOrLineTypeWhatTheLineEditorReads() throws {
        let typed: [(NSEvent.SpecialKey, NSEvent.ModifierFlags, String?)] = [
            (.leftArrow, .option, "\u{1B}b"), (.rightArrow, .option, "\u{1B}f"),
            (.leftArrow, .command, "\u{01}"), (.rightArrow, .command, "\u{05}"), (.delete, .command, "\u{15}"),
            // Any other modifier leaves the key to the program.
            (.leftArrow, [], nil), (.leftArrow, .shift, nil), (.leftArrow, [.option, .shift], nil),
            (.upArrow, .option, nil), (.delete, [], nil),
        ]
        for (key, modifiers, expected) in typed {
            // Caps Lock and the marks that AppKit puts on an arrow key do not change it.
            for extra: NSEvent.ModifierFlags in [[], .capsLock, [.numericPad, .function]] {
                let binding = TerminalView.binding(for: try press(key, modifiers.union(extra)))
                var text: String?
                if case .text(let bound) = binding { text = bound }
                XCTAssertEqual(text, expected, "\(key) \(modifiers) \(extra)")
                if expected == nil { XCTAssertNil(binding) }
            }
        }
    }

    func testKeysThatNoInputMethodTakesReachTheProgram() throws { // #653
        // The terminal echoes each as the program gets it. macOS says nothing of Control-Q: it would insert the next key as is.
        let keys: [(code: UInt16, characters: String, modifiers: NSEvent.ModifierFlags, echo: String)] = [
            (0, "a", [], "a"), (36, "\r", [], "^M"), (53, "\u{1B}", [], "^["), (51, "\u{7F}", [], "^?"),
            (126, "\u{F700}", [.numericPad, .function], "^[[A"), (122, "\u{F704}", .function, "^[OP"),
            (8, "\u{03}", .control, "^C"), (12, "\u{11}", .control, "^Q"), (13, "\u{17}", .control, "^W"),
        ]
        let window = try WindowOfNumberedPanes(script: "stty -icanon -isig -icrnl -ixon; printf ready; read _")
        for key in keys {
            window[1].keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: key.modifiers, timestamp: 0,
                windowNumber: window.window.windowNumber, context: nil, characters: key.characters,
                charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.code)))
        }
        let expected = "ready" + keys.map(\.echo).joined()
        XCTAssertTrue(window[1].session.waitForText(expected), window[1].session.plainText())
    }

    func testALetterThatIsHeldDownReachesTheProgram() throws { // #655
        // macOS says nothing of the repeats when it keeps them for the choice of accents. In the keyboard protocol of
        // Kitty, the program gets them all the same.
        let window = try WindowOfNumberedPanes(script: #"stty -icanon; printf '\033[>11uready'; read _"#)
        XCTAssertTrue(window[1].session.waitForText("ready"))
        for isARepeat in [false, true, true] {
            window[1].keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.window.windowNumber, context: nil, characters: "j",
                charactersIgnoringModifiers: "j", isARepeat: isARepeat, keyCode: 38)))
        }
        let expected = "ready^[[106u^[[106;1:2u^[[106;1:2u"
        XCTAssertTrue(window[1].session.waitForText(expected), window[1].session.plainText())
    }

    func testAnAccentTypedWithTwoKeysReachesTheProgram() throws { // #655
        // Option-E and E. macOS gives the é as the characters of the second key too.
        let window = try WindowOfNumberedPanes(script: "stty -icanon; printf ready; read _")
        for (characters, modifiers) in [("", NSEvent.ModifierFlags.option), ("é", [])] {
            window[1].keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: "e", isARepeat: false, keyCode: 14)))
        }
        XCTAssertTrue(window[1].session.waitForText("readyé"), window[1].session.plainText())
    }

    func testControlTabGoesThroughTheTabs() throws {
        let moves: [(NSEvent.SpecialKey, NSEvent.ModifierFlags, Selector?)] = [
            (.tab, .control, #selector(TabbedWindow.showNextTab(_:))),
            (.tab, [.control, .shift], #selector(TabbedWindow.showPreviousTab(_:))),
            (.backTab, [.control, .shift], #selector(TabbedWindow.showPreviousTab(_:))),
            (.tab, [], nil), (.backTab, .shift, nil), (.tab, .option, nil),
        ]
        for (key, modifiers, expected) in moves {
            var action: Selector?
            if case .action(let bound) = TerminalView.binding(for: try press(key, modifiers)) { action = bound }
            XCTAssertEqual(action, expected, "\(key) \(modifiers)")
        }
    }

    func testOnlyCharactersAreSentAsText() {
        // The Apple logo (U+F8FF) comes right after the characters for the keys (#455).
        for text in [" ", "a", "é", "日本", "👍🏽", "\u{E000}", "\u{F6FF}", "\u{F8FF}", "\u{F900}"] {
            XCTAssertEqual(TerminalView.printable(text), text, text.debugDescription)
        }
        // Nothing, control characters, and the characters AppKit gives the arrow and function keys.
        for text in ["", "\u{0}", "\u{3}", "\u{1B}", "\u{1F}", "\u{7F}", "\u{F700}", "\u{F747}", "\u{F8FE}"] {
            XCTAssertNil(TerminalView.printable(text), text.debugDescription)
        }
    }

    func testEachModifierReachesTheCore() {
        let modifiers: [(NSEvent.ModifierFlags, Int)] = [
            ([], 0), (.shift, UPAA_MOD_SHIFT), (.control, UPAA_MOD_CTRL), (.option, UPAA_MOD_ALT),
            (.command, UPAA_MOD_SUPER), ([.capsLock, .function, .numericPad], 0),
            ([.shift, .control, .option, .command], UPAA_MOD_SHIFT | UPAA_MOD_CTRL | UPAA_MOD_ALT | UPAA_MOD_SUPER),
        ]
        for (flags, expected) in modifiers { XCTAssertEqual(Int(TerminalView.mods(flags)), expected, "\(flags)") }
    }
}
