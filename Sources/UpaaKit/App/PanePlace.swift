import AppKit

/// Where a pane, or a split view with panes, is in the split view around it.
struct PanePlace: Codable, Equatable {
    /// Whether that split view lays its parts out side by side.
    let vertical: Bool
    let index: Int
    /// How much of the length of that split view's parts it takes, from 0 to 1.
    let share: Double

    /// The way from top, a tab's outermost split view, to a view in it; none when the view is top itself.
    static func way(to view: NSView, in top: NSView) -> [PanePlace] {
        guard view !== top, let split = view.superview as? NSSplitView,
              let index = split.arrangedSubviews.firstIndex(of: view) else { return [] }
        let lengths = split.arrangedSubviews.map { split.isVertical ? $0.frame.width : $0.frame.height }
        let total = lengths.reduce(0, +)
        let share = total > 0 ? lengths[index] / total : 1 / CGFloat(lengths.count)
        return way(to: split, in: top) + [PanePlace(vertical: split.isVertical, index: index, share: share)]
    }
}
