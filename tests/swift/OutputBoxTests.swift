import AppKit
import XCTest
@testable import UpaaKit

/// The keys of the box that shows an output before it goes to a Claude Code.
@MainActor
final class OutputBoxTests: XCTestCase {
    private var answers: [Bool] = []
    private var typedBehind = 0

    /// What is behind the box, as a pane is, which would type a key or a paste that the box passes on, and give a program the
    /// buttons.
    private final class Behind: NSView {
        var onKey: (() -> Void)?
        override func keyDown(with event: NSEvent) { onKey?() }
        override func mouseDown(with event: NSEvent) { onKey?() }
        override func rightMouseDown(with event: NSEvent) { onKey?() }
        override func otherMouseDown(with event: NSEvent) { onKey?() }
        @objc func paste(_ sender: Any?) { onKey?() }
        @objc func pasteSelection(_ sender: Any?) { onKey?() }
    }

    private func press(_ characters: String, in box: OutputBox) throws {
        box.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)))
    }

    private func boxOverAPane() throws -> (OutputBox, Behind) {
        let text = try XCTUnwrap(TextForClaude(output: "one", of: "make", code: 0))
        let behind = Behind(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        behind.onKey = { [unowned self] in self.typedBehind += 1 }
        let box = OutputBox(text, id: 1, in: behind.bounds.size) { [unowned self] in self.answers.append($0) }
        behind.addSubview(box)
        return (box, behind)
    }

    func testReturnGivesItEscapeDoesNotAndNoKeyGoesThroughTheBox() throws {
        let (box, behind) = try boxOverAPane()
        defer { withExtendedLifetime(behind) {} }
        for key in ["a", "\t", "1"] { try press(key, in: box) }
        XCTAssertEqual(answers, [])
        try press("\r", in: box)
        try press("\u{1B}", in: box)
        XCTAssertEqual(answers, [true, false])
        XCTAssertEqual(typedBehind, 0)
    }

    /// The menu's keys (Cmd-V) look for who takes them from the box on.
    func testNoPasteAndNoButtonGoesThroughTheBox() throws {
        let (box, behind) = try boxOverAPane()
        defer { withExtendedLifetime(behind) {} }
        for paste in [#selector(TerminalView.paste(_:)), #selector(TerminalView.pasteSelection(_:))] {
            box.tryToPerform(paste, with: nil)
            XCTAssertEqual(typedBehind, 0, "\(paste)")
            typedBehind = 0
        }
        for (button, down) in [box.mouseDown, box.rightMouseDown, box.otherMouseDown].enumerated() {
            down(PointerEvent(at: .zero, button: button))
            XCTAssertEqual(typedBehind, 0, "button \(button)")
            typedBehind = 0
        }
    }

    func testItFitsInASmallPane() throws {
        let output = (1...50).map { "a line \($0) that is longer than a narrow box is wide" }.joined(separator: "\n")
        let text = try XCTUnwrap(TextForClaude(output: output, of: String(repeating: "make ", count: 40), code: 101))
        for size in [NSSize(width: 240, height: 220), NSSize(width: 460, height: 300), NSSize(width: 1200, height: 900)] {
            let pane = NSView(frame: NSRect(origin: .zero, size: size))
            let box = OutputBox(text, id: 1, in: size) { _ in }
            box.add(over: pane)
            box.topAnchor.constraint(equalTo: pane.topAnchor, constant: PaneBox.margin).isActive = true
            pane.layoutSubtreeIfNeeded()
            XCTAssertTrue(pane.bounds.contains(box.frame), "\(box.frame) in \(size)")
        }
    }
}
