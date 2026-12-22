const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;

/// Waits until programs gives the names expected.
pub fn waitForPrograms(self: *Session, expected: []const u8) !void {
    var names: [256]u8 = undefined;
    var n: usize = 0;
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        n = self.programs(&names);
        if (std.mem.eql(u8, names[0..n], expected)) return;
        _ = c.usleep(10 * 1000);
    }
    try std.testing.expectEqualStrings(expected, names[0..n]);
}
