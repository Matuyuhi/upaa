import AppKit

/// A label that shows whole in place under the pointer while it is cut short (#444), as a long file name does in the
/// Finder. A gray label's text is in the main text's color then, on the ground AppKit puts under it.
final class ExpandingLabel: NSTextField {
    private final class Cell: NSTextFieldCell {
        override func draw(withExpansionFrame cellFrame: NSRect, in view: NSView) {
            let own = textColor
            if own == .secondaryLabelColor { textColor = .labelColor }
            super.draw(withExpansionFrame: cellFrame, in: view)
            textColor = own
        }
    }

    override class var cellClass: AnyClass? {
        get { Cell.self }
        set { super.cellClass = newValue }
    }

    /// The label's width and the one its text needs, as AppKit last saw them.
    private var widths: [CGFloat] = []

    /// AppKit looks whether a label is cut short when the label moves, not when only its width or its text changes, so
    /// it is told to look again then.
    override func layout() {
        super.layout()
        let now = [frame.width, intrinsicContentSize.width]
        guard now != widths else { return }
        widths = now
        window?.invalidateCursorRects(for: self)
    }
}
