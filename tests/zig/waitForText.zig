const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;

/// How long a test waits for a program at most, enough for one with much to print or a busy machine, and how often it looks.
pub const limit_us = 10 * std.time.us_per_s;
pub const step_us = 10 * std.time.us_per_ms;

/// Waits until the screen, read into out, has the needle, up to the limit.
pub fn waitForText(self: *Session, needle: []const u8, out: []u8) !void {
    for (0..limit_us / step_us) |_| {
        const n = self.plainText(out) orelse return error.FormatFailed;
        if (std.mem.indexOf(u8, out[0..@min(n, out.len)], needle) != null) return;
        _ = c.usleep(step_us);
    }
    return error.Timeout;
}
