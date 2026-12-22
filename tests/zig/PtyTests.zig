const std = @import("std");
const c = @import("posix");
const Pty = @import("core").Pty;

test "a shell at its prompt is told from one that starts, runs a builtin or runs a program (#405)" {
    // The first sleep stands for a slow startup file: no program of its own in the foreground, and no prompt yet.
    const pty = try Pty.spawn("sleep 0.3; exec /bin/sh", null, .{ .cols = 80, .rows = 24 }, null);
    defer pty.deinit();
    try std.testing.expect(!pty.atPrompt());
    // What is typed, and whether the shell is at its prompt after it.
    for ([_]struct { []const u8, bool }{
        .{ "", true }, .{ "read line\n", false }, .{ "\n", true }, .{ "sleep 60\n", false }, .{ "\x03", true },
    }) |step| {
        try std.testing.expectEqual(step[0].len, pty.write(step[0]));
        var tries: usize = 0;
        while (pty.atPrompt() != step[1] and tries < 50) : (tries += 1) _ = c.usleep(100 * 1000);
        try std.testing.expectEqual(step[1], pty.atPrompt());
    }
}
