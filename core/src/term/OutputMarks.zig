//! Where what the shell's last command printed starts and ends on the terminal. The marks move with the text as it scrolls
//! and is rewrapped.
const OutputMarks = @This();

const vt = @import("ghostty");

/// Where the cursor was when the command started, or where its output starts since it cleared the screen. Has no value once
/// the row is dropped from the scrollback.
start: vt.GhosttyTrackedGridRef = null,
/// How many rows of the screen were over that one, the last of them the prompt's; 0 when that is not marked as a prompt. Of use
/// until the command ends.
rows_above: u16 = 0,
/// The last cell printed when the output ends inside a row, or else the first of the row after it. A cell in the blank
/// end of the last row would not do: a narrower terminal moves it into the text.
end: vt.GhosttyTrackedGridRef = null,
end_inside_row: bool = false,
/// The command started, and start is where.
started: bool = false,
/// And ended, and end is where.
ended: bool = false,
code: i32 = 0,
/// How many commands ended, which tells their outputs apart.
id: u64 = 0,

pub fn deinit(self: *OutputMarks) void {
    vt.ghostty_tracked_grid_ref_free(self.start);
    vt.ghostty_tracked_grid_ref_free(self.end);
}
