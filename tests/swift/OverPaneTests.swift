import AppKit
import XCTest
@testable import UpaaKit

/// What floats over a pane and can have the keyboard: nothing that it gets and does not use reaches the pane behind it.
@MainActor
final class OverPaneTests: XCTestCase {
    /// Calls check with each of them, over a view in a window.
    private func eachOverAPane(_ check: (_ name: String, _ view: NSView, _ behind: ViewBehind) throws -> Void) throws {
        let size = NSSize(width: 500, height: 400)
        let asker = SSHAsker(pid: 1, shell: 1, words: "ssh", command: "ssh a@b")
        func question(_ words: String) -> QuestionBox {
            QuestionBox(SSHQuestion(words, hint: ""), by: asker, in: "", again: false) { _ in }
        }
        for (name, view) in [
            ("output", OutputBox(try XCTUnwrap(TextForClaude(output: "one", of: "make", code: 0)), id: 1, in: size) { _ in }),
            ("password", question("a@b's password: ")),
            ("host", question("The authenticity of host 'b (1.2.3.4)' can't be established.\nGo on (yes/no)? ")),
            ("find", FindBar()),
        ] as [(String, NSView)] {
            let behind = ViewBehind(frame: NSRect(origin: .zero, size: size))
            let window = NSWindow(contentRect: behind.frame, styleMask: .titled, backing: .buffered, defer: true)
            window.contentView = behind
            behind.addSubview(view)
            try check(name, view, behind)
        }
    }

    /// The keyboard is on a button with macOS's Keyboard navigation.
    func testAKeyThatAButtonDoesNotUseGoesNowhere() throws { // #775
        try eachOverAPane { name, view, behind in
            XCTAssertFalse(view.buttons.isEmpty)
            for button in view.buttons {
                XCTAssertEqual(behind.window?.makeFirstResponder(button), true)
                button.keyDown(with: try .key("a"))
            }
            XCTAssertEqual(behind.got, 0, "\(name): of \(view.buttons.count) buttons")
        }
    }

    /// The menu's keys (Cmd-V) look for who takes them from what has the keyboard on.
    func testAPasteGoesNowhere() throws { // #773
        try eachOverAPane { name, view, behind in
            for paste in [#selector(TerminalView.paste(_:)), #selector(TerminalView.pasteSelection(_:))] {
                view.tryToPerform(paste, with: nil)
            }
            XCTAssertEqual(behind.got, 0, name)
        }
    }

    func testAClickGoesNowhere() throws { // #773
        try eachOverAPane { name, view, behind in
            for (button, down) in [view.mouseDown, view.rightMouseDown, view.otherMouseDown].enumerated() {
                down(PointerEvent(at: .zero, button: button))
            }
            XCTAssertEqual(behind.got, 0, name)
        }
    }
}
