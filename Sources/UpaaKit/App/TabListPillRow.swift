import AppKit

/// A tab's row as the design draws it: the selected one in a gray pill with its name in semibold, its text in the
/// label's colors, as in a list that does not have the keyboard. A row with a background color (#302) is a pill of
/// its tint, a little stronger in the gray pill's place.
final class TabListPillRow: GrayRow {
    /// The pill's corner (M5).
    static let radius: CGFloat = 10

    var tint: TabColor? {
        didSet { needsDisplay = true }
    }

    override var isSelected: Bool {
        didSet { weigh() }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        weigh()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if let tint, !isSelected { fillPill(tint.tint(selected: false)) }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        fillPill(tint?.tint(selected: true) ?? Chrome.pill)
    }

    private func fillPill(_ color: NSColor) {
        color.setFill()
        // The row's view takes the space between rows too, which stays clear.
        let pill = bounds.insetBy(dx: 0, dy: TabList.rowGap / 2)
        NSBezierPath(roundedRect: pill, xRadius: Self.radius, yRadius: Self.radius).fill()
    }

    private func weigh() {
        guard let title = (subviews.first as? NSTableCellView)?.textField else { return }
        title.font = .systemFont(ofSize: Chrome.largeText, weight: isSelected ? .semibold : .regular)
    }
}
