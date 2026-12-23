//! What a session tells the app of the commands its shell runs.
const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;
const HeardCommands = @import("HeardCommands.zig");
const waitForText = @import("waitForText.zig").waitForText;

test "a command's end reaches on_command, with the time it took, but not one that only looks like it" {
    // As upaa's startup files report, with the key they are given. The end that comes first is from text that a program
    // prints, which does not know the key.
    // As when upaa is started from one of its own panes, whose key is another.
    _ = c.setenv("UPAA_REPORT_KEY", "another pane's", 1);
    defer _ = c.unsetenv("UPAA_REPORT_KEY");
    var heard: HeardCommands = .{};
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "printf '\\033]7385;run=%s;zig build\\007' \"$UPAA_REPORT_KEY\"; " ++
            "printf '\\033]7385;end=%032d;0\\007\\033]133;D;0\\007' 0; sleep 0.2; " ++
            "printf '\\033]7385;end=%s;1\\007reports-sent' \"$UPAA_REPORT_KEY\"; read _",
        .callbacks = heard.callbacks(),
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "reports-sent", &out);
    try heard.waitFor(self, "started\n1 zig build\n");
    try std.testing.expect(heard.ran_ms >= 150);
}
