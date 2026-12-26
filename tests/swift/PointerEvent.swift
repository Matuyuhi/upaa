import AppKit

/// A movement or a button at a place in the window, as AppKit gives it to a view.
final class PointerEvent: NSEvent {
    private let place: NSPoint
    private let button: Int
    private let modifiers: ModifierFlags
    private let clicks: Int
    private let time: TimeInterval

    /// button is AppKit's number: 0 left, 1 right, 2 middle, 3 back, 4 forward. clicks is 2 for the second of a double click.
    init(at place: NSPoint, button: Int = 0, modifiers: ModifierFlags = [], clicks: Int = 1, time: TimeInterval = 0) {
        self.place = place
        self.button = button
        self.modifiers = modifiers
        self.clicks = clicks
        self.time = time
        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var locationInWindow: NSPoint { place }
    override var buttonNumber: Int { button }
    override var modifierFlags: ModifierFlags { modifiers }
    override var clickCount: Int { clicks }
    override var timestamp: TimeInterval { time }
}
