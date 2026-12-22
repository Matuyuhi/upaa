//! What a session sends to its program (Outbox.zig).
const std = @import("std");
const c = @import("posix");
const Outbox = @import("core").Outbox;
const Session = @import("core").Session;

const testing = std.testing;

/// Waits until the screen shows text.
fn expectShown(session: *Session, text: []const u8) !void {
    const tries = 1000;
    var out: [16 * 1024]u8 = undefined;
    for (0..tries) |_| {
        const n = session.plainText(&out) orelse return error.FormatFailed;
        if (std.mem.indexOf(u8, out[0..@min(n, out.len)], text) != null) return;
        _ = c.usleep(10 * 1000);
    }
    return error.Timeout;
}

/// The processor time this process has used, in nanoseconds.
fn processorTime() i128 {
    var time: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.PROCESS_CPUTIME_ID, &time);
    return @as(i128, time.sec) * std.time.ns_per_s + time.nsec;
}

test "sending does not wait for the program to read, and only so many answers wait" {
    // What kind of terminal this is, and what the clipboard holds, which is refused: more answers than may wait.
    inline for (.{ "\\033[c", "\\033]52;c;?\\007" }) |question| {
        const session = try Session.create(.{
            .size = .{ .cols = 80, .rows = 24 },
            .command = "stty raw -echo; awk 'BEGIN { for (i = 0; i < 200000; i++) printf \"" ++ question ++ "\" }'; echo asked; exec sleep 600",
        });
        defer session.destroy();
        try expectShown(session, "asked");
        const waiting = session.outbox.waiting();
        try testing.expect(waiting > Outbox.answers_max);
        // One answer goes over the limit at most.
        const answer_room = 64;
        try testing.expect(waiting <= Outbox.answers_max + answer_room);
        // Typing does not wait either.
        session.write("x");
        try testing.expectEqual(waiting + 1, session.outbox.waiting());
        // Waiting for room takes no processor time.
        const before = processorTime();
        _ = c.usleep(500 * 1000);
        try testing.expect(processorTime() - before < 100 * std.time.ns_per_ms);
    }
}

test "a long paste reaches a program that writes as it reads, whole and in order" {
    const session = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "stty raw -echo; echo ready; head -c 2000000 | tee /dev/tty | shasum -a 256; exec cat",
    });
    defer session.destroy();
    try expectShown(session, "ready");
    // As many characters as fill whole rows, so that the sum stays on one.
    const text = try testing.allocator.alloc(u8, 2_000_000);
    defer testing.allocator.free(text);
    for (text, 0..) |*char, i| char.* = "0123456789abcdefghijklmnopqrstuvwxyz-"[i % 37];
    try testing.expectEqual(Session.PasteResult.pasted, session.paste(text, false));
    var sum: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(text, &sum, .{});
    try expectShown(session, &std.fmt.bytesToHex(sum, .lower));
    try testing.expectEqual(@as(usize, 0), session.outbox.waiting());
}

test "an answer waits behind a long paste" {
    // Asks once the paste has begun, then shows what comes after it.
    const session = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "stty raw -echo; echo ready; dd bs=1 count=1 > /dev/null 2>&1; printf '\\033[5n'; tr -ud x | head -c 4 | cat -v; exec cat",
    });
    defer session.destroy();
    try expectShown(session, "ready");
    const text = try testing.allocator.alloc(u8, 2 * Outbox.answers_max);
    defer testing.allocator.free(text);
    @memset(text, 'x');
    try testing.expectEqual(Session.PasteResult.pasted, session.paste(text, false));
    try expectShown(session, "^[[0n");
}
