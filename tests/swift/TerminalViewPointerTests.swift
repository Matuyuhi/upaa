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
        // The middle, back and forward, and one more, which programs have no code for.
        for button in 2...5 {
            pane.otherMouseDown(with: PointerEvent(at: from, button: button))
            pane.otherMouseDragged(with: PointerEvent(at: to, button: button))
            pane.otherMouseUp(with: PointerEvent(at: to, button: button))
        }
        let expected = ["2M", "34M", "2m", "1M", "33M", "1m", "128M", "160M", "128m", "129M", "161M", "129m"]
        wait(for: "\(expected.count) events") { self.reports(to: pane).count >= expected.count }
        XCTAssertEqual(reports(to: pane), expected)
    }

    // TEMPORARY, taken out with the fix: what a movement costs.
    func testCostOfAMovement() throws {
        let window = try WindowOfNumberedPanes(script: "stty raw -echo; printf '\\033[?1003h\\033[?1006hready'; cat >/dev/null")
        window.window.contentView?.layoutSubtreeIfNeeded()
        let pane = window[1]
        let events = [PointerEvent(at: place(0.3, 0.5, in: pane)), PointerEvent(at: place(0.6, 0.5, in: pane))]
        let count = 20_000
        func cost(_ name: String, _ body: (Int) -> Void) {
            let start = ProcessInfo.processInfo.systemUptime
            for i in 0..<count { body(i) }
            print("COST \(name): \((ProcessInfo.processInfo.systemUptime - start) / Double(count) * 1_000_000) us")
        }
        for _ in 0..<3 {
            cost("mouseMoved as it is") { _ in pane.mouseMoved(with: events[0]) }
            cost("a hit test") { _ in _ = window.window.contentView?.hitTest(events[0].locationInWindow) }
            cost("a report in the same cell") { _ in pane.session.reportMouse(pane.pointer(1, events[0])) }
            cost("a report in another cell") { pane.session.reportMouse(pane.pointer(1, events[$0 % 2])) }
        }
    }
}
