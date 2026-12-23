const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;

test "the scrollback is compressed once the program is quiet, and again once it was read, keeps what it holds, and goes on with what is printed later" {
    const session = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "seq 1 4000; printf seq-done; read _; echo after-it; read _",
    });
    defer session.destroy();
    var screen: [4096]u8 = undefined;
    try waitForText(session, "seq-done", &screen);
    try std.testing.expectEqual(0, try compressedPages(session));

    const gpa = std.testing.allocator;
    const before = try gpa.alloc(u8, 1024 * 1024);
    defer gpa.free(before);
    const after = try gpa.alloc(u8, before.len);
    defer gpa.free(after);

    const kept = before[0..session.history(before)];
    try std.testing.expect(std.mem.indexOf(u8, kept, "1\r\n2\r\n3\r\n") != null);
    try waitForCompression(session);
    try std.testing.expectEqualStrings(kept, after[0..session.history(after)]);
    try waitForCompression(session);

    session.write("\n");
    try waitForText(session, "after-it", &screen);
    try std.testing.expect(std.mem.indexOf(u8, after[0..session.history(after)], "3999\r\n4000\r\nseq-done") != null);
}

fn compressedPages(session: *Session) !u64 {
    session.lock();
    defer session.unlock();
    var usage = std.mem.zeroes(vt.GhosttyTerminalMemoryUsage);
    usage.size = @sizeOf(vt.GhosttyTerminalMemoryUsage);
    if (vt.ghostty_terminal_get(session.terminal, vt.GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &usage) != vt.GHOSTTY_SUCCESS) return error.NoUsage;
    return usage.primary_compressed_pages;
}

/// The session starts it by itself, seconds after the last output.
fn waitForCompression(session: *Session) !void {
    for (0..200) |_| {
        if (try compressedPages(session) > 0) return;
        _ = c.usleep(100 * std.time.us_per_ms);
    }
    return error.Timeout;
}
