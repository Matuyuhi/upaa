import AppKit

extension NSView {
    /// The terminals in a tab's view, from left to right and top to bottom; a zoomed or folded pane where it was.
    var terminals: [TerminalView] {
        if let terminal = self as? TerminalView { return [terminal] }
        if let slot = self as? ZoomSlot { return [slot.pane] }
        return (self as? PaneSplit)?.parts.flatMap { $0.terminals } ?? []
    }

    /// Whether it has nothing to show, as its panes are all among the folded ones.
    func isFolded(among folded: [TerminalView]) -> Bool {
        let panes = terminals
        return !panes.isEmpty && panes.allSatisfy { folded.contains($0) }
    }
}
