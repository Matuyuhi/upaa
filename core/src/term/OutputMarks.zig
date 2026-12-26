//! Where what the shell's last command printed starts and ends on the terminal. The marks move with the text as it scrolls
//! and is rewrapped.
const OutputMarks = @This();

const vt = @import("ghostty");
const ShellCommand = @import("ShellCommand.zig");

/// Where the cursor was when the command started, or where its output starts since it cleared the screen. Has no value once
/// the row is dropped from the scrollback.
start: vt.GhosttyTrackedGridRef = null,
/// The first cell of the row over that one, where the prompt or what was typed after it is.
prompt: vt.GhosttyTrackedGridRef = null,
/// Whether the prompt is still on the screen while the command runs. When it goes, the command cleared the screen.
has_prompt: bool = false,
/// The last cell printed when the output ends inside a row, or else the first of the row after it. A cell in the blank
/// end of the last row would not do: a narrower terminal moves it into the text.
end: vt.GhosttyTrackedGridRef = null,
end_inside_row: bool = false,
/// The command started, and start is where.
started: bool = false,
/// And ended, and end is where.
ended: bool = false,
code: i32 = 0,
/// What was typed for the command, as much as ShellCommand keeps: typed[0..typed_len]. There, a line that fish cannot read
/// takes its place.
typed: [ShellCommand.typed_max]u8 = undefined,
typed_len: usize = 0,
/// How many commands ended, which tells their outputs apart.
id: u64 = 0,

pub fn deinit(self: *OutputMarks) void {
    vt.ghostty_tracked_grid_ref_free(self.start);
    vt.ghostty_tracked_grid_ref_free(self.prompt);
    vt.ghostty_tracked_grid_ref_free(self.end);
}
