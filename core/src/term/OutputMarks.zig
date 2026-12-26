//! Where what the shell's last command printed starts and ends on the terminal. The marks move with the text as it scrolls
//! and is rewrapped.
const OutputMarks = @This();

const vt = @import("ghostty");

/// Where the cursor was when the command started, or where its output starts since it cleared the screen. Has no value once
/// the row is dropped from the scrollback.
start: vt.GhosttyTrackedGridRef = null,
/// The first cell of the row over start, where the prompt or what was typed after it is. It is erased when the command clears
/// the screen. Of use until the command ends, like the two after it.
prompt: vt.GhosttyTrackedGridRef = null,
/// Whether there is such a row, by the shell's marks, and start has not moved up yet for a cleared screen.
has_prompt: bool = false,
/// How many rows of the screen are over start.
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
    vt.ghostty_tracked_grid_ref_free(self.prompt);
    vt.ghostty_tracked_grid_ref_free(self.end);
}
