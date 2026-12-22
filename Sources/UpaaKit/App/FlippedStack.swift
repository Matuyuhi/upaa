import AppKit

/// A page's stack, its first group at the top.
final class FlippedStack: NSStackView {
    override var isFlipped: Bool { true }
}
