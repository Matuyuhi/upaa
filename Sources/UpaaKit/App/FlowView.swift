import AppKit

/// Lays its subviews out left to right in rows, wrapping at its own width, and is as high as its rows.
final class FlowView: NSView {
    private let spacing: CGFloat = 4

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: arrange(apply: false))
    }

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        if widthChanged { invalidateIntrinsicContentSize() }
    }

    override func layout() {
        super.layout()
        arrange(apply: true)
    }

    /// Places the subviews when apply, and returns the height of their rows.
    @discardableResult private func arrange(apply: Bool) -> CGFloat {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.fittingSize
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            if apply { view.frame = NSRect(x: x, y: y, width: min(size.width, bounds.width), height: size.height) }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return y + rowHeight
    }
}
