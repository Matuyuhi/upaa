const vt = @import("ghostty");
const Match = @import("Match.zig").Match;

/// What updateRenderState found besides the screen.
pub const Update = struct {
    /// Matches written.
    matches: usize = 0,
    /// The web address to underline (underlineLink).
    link: ?Match = null,
    /// The search has more of the scrollback to go through, so the screen should be drawn again soon.
    searching: bool = false,
    /// The rows there are to scroll through, the row at the top of the view, and the rows in view, for the scroller.
    scrollbar: vt.GhosttyTerminalScrollbar = .{ .total = 0, .offset = 0, .len = 0 },
    /// Milliseconds until the program has held the screen for as long as it may (holdLeft), when the screen should be
    /// drawn again. 0 while it does not hold it.
    hold_ms: u32 = 0,
};
