const std = @import("std");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;

/// More parts than the scrollback of these tests can have, so that a compression that never ends fails.
const most_parts = 100_000;

fn compressAll(session: *Session) !void {
    for (0..most_parts) |_| {
        if (!session.compress()) return;
    }
    return error.NeverDone;
}

test "compressing the scrollback keeps what it holds, and what is printed later goes on after it" {
    const session = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "seq 1 4000; printf seq-done; read _; echo after-it; read _",
    });
    defer session.destroy();
    var screen: [4096]u8 = undefined;
    try waitForText(session, "seq-done", &screen);

    const gpa = std.testing.allocator;
    const before = try gpa.alloc(u8, 1024 * 1024);
    defer gpa.free(before);
    const after = try gpa.alloc(u8, before.len);
    defer gpa.free(after);

    const kept = before[0..session.history(before)];
    try std.testing.expect(std.mem.indexOf(u8, kept, "1\r\n2\r\n3\r\n") != null);
    try compressAll(session);
    try std.testing.expectEqualStrings(kept, after[0..session.history(after)]);

    session.write("\n");
    try waitForText(session, "after-it", &screen);
    try std.testing.expect(std.mem.indexOf(u8, after[0..session.history(after)], "3999\r\n4000\r\nseq-done") != null);
}

test "an empty scrollback has nothing to compress" {
    const session = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo ready; read _" });
    defer session.destroy();
    var screen: [4096]u8 = undefined;
    try waitForText(session, "ready", &screen);
    try compressAll(session);
    try std.testing.expect(std.mem.indexOf(u8, screen[0..session.plainText(&screen).?], "ready") != null);
}
