const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;
const wait = @import("waitForText.zig");

/// Waits until programs gives the names expected, up to the limit.
pub fn waitForPrograms(self: *Session, expected: []const u8) !void {
    var names: [256]u8 = undefined;
    var n: usize = 0;
    for (0..wait.limit_us / wait.step_us) |_| {
        n = self.programs(&names);
        if (std.mem.eql(u8, names[0..n], expected)) return;
        _ = c.usleep(wait.step_us);
    }
    try std.testing.expectEqualStrings(expected, names[0..n]);
}
