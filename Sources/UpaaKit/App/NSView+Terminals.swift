import AppKit

extension NSView {
    /// The terminals in a tab's view, from left to right and top to bottom; a zoomed pane where it was.
    var terminals: [TerminalView] {
        if let terminal = self as? TerminalView { return [terminal] }
        if let slot = self as? ZoomSlot { return [slot.pane] }
        return (self as? NSSplitView)?.arrangedSubviews.flatMap { $0.terminals } ?? []
    }
}
