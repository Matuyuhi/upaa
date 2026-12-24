import AppKit
import XCTest
@testable import UpaaKit

/// What a program that asks for the mouse gets when the pointer moves over its pane, and from the buttons besides the left.
@MainActor
final class TerminalViewPointerTests: XCTestCase {
    /// A movement or a button at a place in the window, as AppKit gives it to a view.
    private final class PointerEvent: NSEvent {
        private let place: NSPoint
        private let button: Int
        private let modifiers: ModifierFlags

        /// button is AppKit's number: 0 left, 1 right, 2 middle, 3 back, 4 forward.
        init(at place: NSPoint, button: Int = 0, modifiers: ModifierFlags = []) {
            self.place = place
            self.button = button
            self.modifiers = modifiers
            super.init()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override var locationInWindow: NSPoint { place }
        override var buttonNumber: Int { button }
        override var modifierFlags: ModifierFlags { modifiers }
        override var timestamp: TimeInterval { 0 }
    }

    /// A window whose pane runs a program that asks for every movement in the SGR encoding. The terminal echoes what the
    /// program gets, an escape as ^[.
    private func windowOfMouseProgram() throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(script: "printf '\\033[?1003h\\033[?1006hready'; read _")
        window.window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    /// The events the program got, each as its button's code and M, or m for a release.
    private func reports(to pane: TerminalView) -> [String] {
        pane.session.plainText().replacingOccurrences(of: "\n", with: "").components(separatedBy: "^[[<").dropFirst().map {
            ($0.components(separatedBy: ";").first ?? "") + ($0.last.map(String.init) ?? "")
        }
    }

    /// A place in the window, as parts of the pane's width and height.
    private func place(_ x: CGFloat, _ y: CGFloat, in pane: TerminalView) -> NSPoint {
        pane.convert(NSPoint(x: pane.bounds.width * x, y: pane.bounds.height * y), to: nil)
    }

    func testTheProgramHearsOfThePointerMovingOverItsPane() throws {
        let window = try windowOfMouseProgram()
        let pane = window[1]
        // Not with Shift, which is for selecting, nor over what floats above the pane.
        pane.mouseMoved(with: PointerEvent(at: place(0.6, 0.5, in: pane), modifiers: .shift))
        pane.addSubview(NSView(frame: NSRect(x: 0, y: 0, width: pane.bounds.width / 2, height: pane.bounds.height)))
        pane.mouseMoved(with: PointerEvent(at: place(0.3, 0.5, in: pane)))
        pane.mouseMoved(with: PointerEvent(at: place(0.7, 0.5, in: pane)))
        pane.mouseMoved(with: PointerEvent(at: place(0.8, 0.5, in: pane)))
        wait(for: "two movements") { self.reports(to: pane).count >= 2 }
        XCTAssertEqual(reports(to: pane), ["35M", "35M"])
    }

    func testEachButtonIsReportedAsItselfAndWhileItDrags() throws {
        let window = try windowOfMouseProgram()
        let pane = window[1]
        let from = place(0.3, 0.5, in: pane), to = place(0.6, 0.5, in: pane)
        pane.rightMouseDown(with: PointerEvent(at: from, button: 1))
        pane.rightMouseDragged(with: PointerEvent(at: to, button: 1))
        pane.rightMouseUp(with: PointerEvent(at: to, button: 1))
        // One that programs have no code for, then the middle, back and forward.
        for button in [5, 2, 3, 4] {
            pane.otherMouseDown(with: PointerEvent(at: from, button: button))
            pane.otherMouseDragged(with: PointerEvent(at: to, button: button))
            pane.otherMouseUp(with: PointerEvent(at: to, button: button))
        }
        let expected = ["2M", "34M", "2m", "1M", "33M", "1m", "128M", "160M", "128m", "129M", "161M", "129m"]
        wait(for: "\(expected.count) events") { self.reports(to: pane).count >= expected.count }
        XCTAssertEqual(reports(to: pane), expected)
    }

    /// Shift pressed or let go while a button is held changes neither who gets the button nor its release.
    func testAButtonStaysWithWhoGotItsPressWhateverShiftDoes() throws {
        let window = try windowOfMouseProgram()
        let pane = window[1]
        let from = place(0.3, 0.5, in: pane), to = place(0.6, 0.5, in: pane)
        typealias Button = (down: (NSEvent) -> Void, drag: (NSEvent) -> Void, up: (NSEvent) -> Void, number: Int)
        let left: Button = (pane.mouseDown, pane.mouseDragged, pane.mouseUp, 0)
        let right: Button = (pane.rightMouseDown, pane.rightMouseDragged, pane.rightMouseUp, 1)
        let middle: Button = (pane.otherMouseDown, pane.otherMouseDragged, pane.otherMouseUp, 2)
        for (button, down, later) in [(left, NSEvent.ModifierFlags.shift, NSEvent.ModifierFlags()), (middle, .shift, []),
                                      (left, [], .shift), (right, [], .shift), (middle, [], .shift)] {
            button.down(PointerEvent(at: from, button: button.number, modifiers: down))
            button.drag(PointerEvent(at: to, button: button.number, modifiers: later))
            button.up(PointerEvent(at: to, button: button.number, modifiers: later))
        }
        // Only of the last three, with 4 added for Shift.
        let expected = ["0M", "36M", "4m", "2M", "38M", "6m", "1M", "37M", "5m"]
        wait(for: "\(expected.count) events") { self.reports(to: pane).count >= expected.count }
        XCTAssertEqual(reports(to: pane), expected)
    }

    /// The other side of the same: a selection begun with Shift goes on without it.
    func testASelectionBegunWithShiftGoesOnWithoutIt() throws {
        let window = try windowOfMouseProgram()
        let pane = window[1]
        // Along the first line, which says ready, by cells.
        func place(_ column: CGFloat) -> NSPoint {
            let cell = pane.renderer.cellSize, padding = pane.renderer.padding
            let x = CGFloat(padding.horizontal) + column * CGFloat(cell.width)
            let y = CGFloat(padding.top) + CGFloat(cell.height) / 2
            return pane.convert(NSPoint(x: x / pane.scale, y: pane.bounds.height - y / pane.scale), to: nil)
        }
        pane.mouseDown(with: PointerEvent(at: place(0.1), modifiers: .shift))
        pane.mouseDragged(with: PointerEvent(at: place(2.9)))
        pane.mouseDragged(with: PointerEvent(at: place(4.9)))
        pane.mouseUp(with: PointerEvent(at: place(4.9)))
        XCTAssertEqual(pane.session.selectionText(), "ready")
    }
}
