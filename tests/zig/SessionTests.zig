const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Session = @import("core").Session;

test "what a program sends is counted, and nothing while it is silent (#410)" {
    const session = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf abc; read _; printf defg; read _" });
    defer session.destroy();
    const first = "abc".len;
    try waitForReceived(session, first);

    // The terminal shows the Enter as a new line, then the program goes on.
    session.write("\n");
    try waitForReceived(session, first + "\r\n".len + "defg".len);
}

test "text takes the cells that Claude Code counts for it, also after a reset (#698)" {
    const session = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read _" });
    defer session.destroy();
    // Counted by Claude Code 2.1.358: how far after each, pasted into its input, it puts the next character.
    const counted = [_]struct { []const u8, u16 }{
        // Emoji of several characters: people, skin tones, flags, and what U+FE0F makes an emoji.
        .{ "👨‍👩‍👧", 2 },
        .{ "👨‍👩‍👧‍👦", 2 },
        .{ "👩🏽‍💻", 2 },
        .{ "👍🏽", 2 },
        .{ "☝🏽", 2 },
        .{ "🇯🇵", 2 },
        .{ "🏳️‍🌈", 2 },
        .{ "⚠️", 2 },
        .{ "❤️", 2 },
        .{ "1️⃣", 2 },
        // Of one, and the same characters as text.
        .{ "✅", 2 },
        .{ "⚠", 1 },
        .{ "❤", 1 },
        .{ "⏺", 1 },
        // Letters with marks, whole and halfwidth.
        .{ "か\u{3099}", 2 },
        .{ "ｶﾞ", 2 },
        .{ "e\u{301}", 1 },
    };
    for ([_][]const u8{ "", "\x1bc" }) |reset| {
        session.feed(reset);
        for (counted) |row| {
            const text, const cells = row;
            errdefer std.debug.print("{s}\n", .{text});
            session.feed("\r");
            session.feed(text);
            session.lock();
            defer session.unlock();
            try std.testing.expectEqual(cells, session.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_X));
        }
    }
}

fn waitForReceived(session: *Session, count: u64) !void {
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        if (session.received.load(.monotonic) == count) return;
        _ = c.usleep(10 * std.time.us_per_ms);
    }
    return error.Timeout;
}
