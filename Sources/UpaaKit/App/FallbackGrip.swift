import AppKit

/// A fallback's handle: dragging it up or down moves its row in the list, and dropping it runs onDrop.
final class FallbackGrip: NSImageView {
    var onDrop: (() -> Void)?
    private var moved = false

    override var mouseDownCanMoveWindow: Bool { false }

    /// Keeps the click here, so that the drag that follows comes here too, and closes the hand while it is held.
    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let row = superview, let list = row.superview as? NSStackView else { return }
        let y = list.convert(event.locationInWindow, from: nil).y
        // The row under the pointer takes this one's place.
        guard let target = list.arrangedSubviews.firstIndex(where: { $0.frame.minY <= y && y < $0.frame.maxY }),
              let current = list.arrangedSubviews.firstIndex(of: row), target != current else { return }
        list.removeArrangedSubview(row)
        list.insertArrangedSubview(row, at: target)
        moved = true
        // The rows slide to their new places.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            context.allowsImplicitAnimation = true
            list.layoutSubtreeIfNeeded()
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        if moved { onDrop?() }
        moved = false
    }
}
