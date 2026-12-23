import AppKit

/// The split between a tab's panes (A3, 6): a line of the design's color, kept below the toolbar, and short of the
/// ends of the panes beside it.
final class PaneSplit: NSSplitView {
    /// How far a line between panes side by side stops short of their top and bottom (A3, 6).
    private static let lineInset: CGFloat = 6

    convenience init(vertical: Bool) {
        self.init(frame: .zero)
        isVertical = vertical
        dividerStyle = .thin
    }

    override var dividerColor: NSColor { Chrome.line }

    override func drawDivider(in rect: NSRect) {
        var line = rect
        if isVertical, let window {
            // The part of the window that no toolbar covers.
            line = rect.intersection(convert(window.contentLayoutRect, from: nil)).insetBy(dx: 0, dy: Self.lineInset)
        }
        guard !line.isEmpty else { return }
        dividerColor.setFill()
        line.fill()
    }
}
