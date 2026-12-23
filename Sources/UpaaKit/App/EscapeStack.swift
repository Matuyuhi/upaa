import AppKit

/// A sheet's stack that takes Escape itself, for a sheet where none of the buttons does what Escape should.
final class EscapeStack: NSStackView {
    var onEscape: () -> Void = {}

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.cancels else { return super.performKeyEquivalent(with: event) }
        onEscape()
        return true
    }
}
