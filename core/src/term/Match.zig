const vt = @import("ghostty");

/// A match of the find bar's search in view, from its first cell to its last, in viewport cells.
/// A match that runs over the top or bottom of the view is cut at the edge.
pub const Match = struct {
    start: vt.GhosttyPointCoordinate,
    end: vt.GhosttyPointCoordinate,
    /// The match that findNext moved to, which the find bar counts.
    selected: bool = false,
};
