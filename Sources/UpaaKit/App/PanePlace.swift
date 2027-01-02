import AppKit

/// Where a pane, or a split view with panes, is in the split view around it.
struct PanePlace: Codable, Equatable {
    /// Whether that split view lays its parts out side by side.
    let vertical: Bool
    let index: Int
    /// How much of the length of that split view's parts it takes, from 0 to 1, or took before it was folded.
    let share: Double

    /// The way from top, a tab's outermost split view, to a view in it; none when the view is top itself.
    static func way(to view: NSView, in top: NSView) -> [PanePlace] {
        guard let split = (top as? PaneSplit)?.split(with: view), let index = split.parts.firstIndex(of: view) else { return [] }
        return way(to: split, in: top) + [PanePlace(vertical: split.isVertical, index: index, share: split.shares[index])]
    }
}
