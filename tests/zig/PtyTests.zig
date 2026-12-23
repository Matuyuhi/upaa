//! What a pane's shell is started with.
const std = @import("std");
const Pty = @import("core").Pty;

test "a login shell without upaa's startup files, which would not take the key for reports out, is not given it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for ([_]struct { command: ?[*:0]const u8, has_files: bool, given: bool }{
        .{ .command = null, .has_files = false, .given = false },
        .{ .command = null, .has_files = true, .given = true },
        .{ .command = "exit", .has_files = false, .given = true },
    }) |case| {
        const env = try Pty.childEnv(arena.allocator(), case.command, if (case.has_files) .{ .name = "ZDOTDIR", .value = "/upaa/zsh" } else null, "the key");
        var given = false;
        for (env) |entry| given = given or std.mem.eql(u8, std.mem.span(entry.?), "UPAA_REPORT_KEY=the key");
        try std.testing.expectEqual(case.given, given);
    }
}

test "only a shell known to show what is typed itself is taken for one, wherever it is installed" {
    for ([_][]const u8{ "/bin/zsh", "/opt/homebrew/bin/fish", "bash" }) |shell| try std.testing.expect(Pty.editsLines(shell));
    for ([_][]const u8{ "/bin/dash", "/bin/ksh", "/opt/zsh/bin/other", "" }) |shell| try std.testing.expect(!Pty.editsLines(shell));
}

test "a terminal opens while another closes, however many are open (#527)" {
    // macOS makes room for 16 terminals at a time, so this fills that room a few times.
    const most_open = 64;
    const closed_at_each = 40;
    const size: Pty.Size = .{ .cols = 80, .rows = 24 };
    var open: [most_open]Pty = undefined;
    for (&open, 0..) |*held, n| {
        errdefer for (open[0..n]) |pty| pty.deinit();
        for (0..closed_at_each) |_| (try Pty.spawn("exec cat", null, size, null, "")).deinit();
        held.* = try Pty.spawn("exec cat", null, size, null, "");
    }
    for (open) |pty| pty.deinit();
}
