import AppKit

/// Holds the selected tab's view and gives it all of its own size each time it is laid out. The host runs up under
/// the toolbar, so the panes along its top keep their text below the toolbar.
final class PaneHost: NSView {
    override func layout() {
        super.layout()
        // The window's layout rect is the part that no toolbar covers.
        let covered = window.map { max(0, bounds.maxY - convert($0.contentLayoutRect, from: nil).maxY) } ?? 0
        for view in subviews {
            view.frame = bounds
            view.layoutSubtreeIfNeeded()
            // Not the folded ones, which are in no window.
            for pane in view.terminals where pane.isDescendant(of: view) {
                let touchesTop = abs(pane.convert(pane.bounds, to: self).maxY - bounds.maxY) < 1
                pane.topInset = touchesTop ? covered : 0
            }
        }
    }
}
