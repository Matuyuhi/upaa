import AppKit

extension NSWindow {
    /// Puts the window slightly below and to the right of the other.
    func cascade(from other: NSWindow) {
        setFrameTopLeftPoint(cascadeTopLeft(from: NSPoint(x: other.frame.minX, y: other.frame.maxY)))
    }
}
