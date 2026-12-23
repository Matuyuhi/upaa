import AppKit

/// A turn of a mouse's wheel, or a movement of two fingers, at a place in the window, as AppKit gives it to a view.
final class WheelEvent: NSEvent {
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
