//! A line of upaa's own between a command and what it prints (#806).
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const outputIsEmpty = @import("output.zig").outputIsEmpty;
const moveOutputStart = @import("output.zig").moveOutputStart;

/// The design's orange in light and dark mode, Chrome.warning in Chrome.swift.
const orange = .{ .light = "\x1b[38;2;196;85;0m", .dark = "\x1b[38;2;255;159;10m" };
const line_end = "\x1b[0m\r\n";

/// Writes the line under the line of the command that runs. Only while the command has printed nothing and nothing was typed
/// for it: what runs there later, such as a shell or tmux on the far side of ssh, goes by the rows it has drawn, and a line
/// between them would break its screen. Returns whether it did. The line has no control characters.
pub fn warn(self: *Session, line: []const u8) bool {
    {
        self.lock();
        defer self.unlock();
        if (!outputIsEmpty(self) or !self.get(bool, vt.GHOSTTY_TERMINAL_DATA_VT_GROUND)) return false;
        const color: []const u8 = if (self.dark orelse false) orange.dark else orange.light;
        for ([_][]const u8{ color, line, line_end }) |part| vt.ghostty_terminal_vt_write(self.terminal, part.ptr, part.len);
        moveOutputStart(self);
    }
    self.changed();
    return true;
}
