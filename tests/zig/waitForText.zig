const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;

/// Waits until the screen, read into out, has the needle: 10 seconds at most, enough for a program with much to print.
pub fn waitForText(self: *Session, needle: []const u8, out: []u8) !void {
    for (0..1000) |_| {
        const n = self.plainText(out) orelse return error.FormatFailed;
        if (std.mem.indexOf(u8, out[0..@min(n, out.len)], needle) != null) return;
        _ = c.usleep(10 * 1000);
    }
    return error.Timeout;
}
