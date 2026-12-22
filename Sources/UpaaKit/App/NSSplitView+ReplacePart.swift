import AppKit

extension NSSplitView {
    /// Puts view in the place of one of the parts, at its size and with the dividers where they were. A new split view
    /// has no size of its own yet, and AppKit would leave it without one (#466).
    func replacePart(_ old: NSView, with view: NSView) {
        guard let index = arrangedSubviews.firstIndex(of: old) else { return }
        let ends = arrangedSubviews.dropLast().map { isVertical ? $0.frame.maxX : $0.frame.maxY }
        view.frame = old.frame
        old.removeFromSuperview()
        insertArrangedSubview(view, at: index)
        for (index, end) in ends.enumerated() { setPosition(end, ofDividerAt: index) }
    }
}
