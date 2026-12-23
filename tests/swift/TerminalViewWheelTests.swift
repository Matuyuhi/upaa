import AppKit
import XCTest
@testable import UpaaKit

/// What a program that asks for the mouse gets when the wheel turns over its pane.
@MainActor
final class TerminalViewWheelTests: XCTestCase {
    /// A turn of a mouse's wheel, or a movement of two fingers, at a place in the window, as AppKit gives it to a view.
    private final class WheelEvent: NSEvent {
        private let delta: CGVector
        private let precise: Bool
        private let place: NSPoint
        private let modifiers: ModifierFlags

        /// By lines, as a mouse's wheel, or with precise by points, as a trackpad.
        init(_ dx: CGFloat, _ dy: CGFloat, precise: Bool = false, at place: NSPoint, modifiers: ModifierFlags = []) {
            delta = CGVector(dx: dx, dy: dy)
            self.precise = precise
            self.place = place
            self.modifiers = modifiers
            super.init()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override var type: EventType { .scrollWheel }
        override var scrollingDeltaX: CGFloat { delta.dx }
        override var scrollingDeltaY: CGFloat { delta.dy }
        override var hasPreciseScrollingDeltas: Bool { precise }
        override var locationInWindow: NSPoint { place }
        override var modifierFlags: ModifierFlags { modifiers }
        override var timestamp: TimeInterval { 0 }
    }

    /// A trackpad's movement of a few columns, whatever the size of the font.
    private static let swipe: CGFloat = 100

    /// Turns the wheel over a pane whose program asks for the mouse in the SGR encoding. The terminal echoes what the
    /// program gets, an escape as ^[.
    private func echo(of event: (NSPoint) -> NSEvent, until expected: String) throws -> Bool {
        let window = try WindowOfNumberedPanes(script: "printf '\\033[?1000h\\033[?1006hready'; read _")
        window.window.contentView?.layoutSubtreeIfNeeded()
        let pane = window[1]
        pane.scrollWheel(with: event(pane.convert(NSPoint(x: pane.bounds.midX, y: pane.bounds.midY), to: nil)))
        return pane.session.waitForText(expected)
    }

    func testAProgramThatAsksForTheMouseHearsEachWay() throws {
        // Up, down, left and right; positive is toward the start.
        for (dx, dy, button) in [(0, 1, 64), (0, -1, 65), (1, 0, 66), (-1, 0, 67)] {
            for precise in [false, true] {
                let unit = precise ? Self.swipe : 1
                XCTAssertTrue(try echo(of: { WheelEvent(CGFloat(dx) * unit, CGFloat(dy) * unit, precise: precise, at: $0) },
                                       until: "ready^[[<\(button);"), "\(button) \(precise)")
            }
        }
    }

    /// macOS gives a mouse's wheel turned with Shift as one that goes sideways.
    func testShiftAndTheWheelGoSideways() throws {
        XCTAssertTrue(try echo(of: { WheelEvent(-1, 0, at: $0, modifiers: .shift) }, until: "ready^[[<67;"))
    }
}
