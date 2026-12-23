//! What a pane's shell is started with, whether it starts, and whether what is typed to it shows.
const std = @import("std");
const c = @import("posix");
const Pty = @import("core").Pty;
const file_limit = @import("core").file_limit;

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

test "more terminals open than upaa was started with room for files, and their programs keep that limit (#588)" {
    const few = 64;
    var before: c.struct_rlimit = undefined;
    try std.testing.expectEqual(@as(c_int, 0), c.getrlimit(c.RLIMIT_NOFILE, &before));
    defer {
        _ = c.setrlimit(c.RLIMIT_NOFILE, &before);
        // Or the programs of every later test get the few.
        file_limit.started_with = null;
    }
    try std.testing.expectEqual(@as(c_int, 0), c.setrlimit(c.RLIMIT_NOFILE, &.{ .rlim_cur = few, .rlim_max = before.rlim_max }));

    const size: Pty.Size = .{ .cols = 80, .rows = 24 };
    var open: [few + 1]Pty = undefined;
    var count: usize = 0;
    defer for (open[0..count]) |pty| pty.deinit();
    for (&open) |*pty| {
        pty.* = try Pty.spawn("ulimit -n; exec cat", null, size, null, "");
        count += 1;
    }
    for ([_]Pty{ open[0], open[few] }) |pty| {
        var fd: c.struct_pollfd = .{ .fd = pty.master, .events = c.POLLIN, .revents = 0 };
        const longest_ms = 10_000;
        try std.testing.expectEqual(@as(c_int, 1), c.poll(&fd, 1, longest_ms));
        var out: [16]u8 = undefined;
        const n: usize = @intCast(c.read(pty.master, &out, out.len));
        try std.testing.expectEqualStrings(std.fmt.comptimePrint("{d}\r\n", .{few}), out[0..n]);
    }
}

test "a line typed unseen, as a password is, is told from one shown and from keys read one by one" {
    const pty = try Pty.spawn("read shown; stty -echo; read hidden; stty -icanon; read keys", null, .{ .cols = 80, .rows = 24 }, null, "");
    defer pty.deinit();
    try std.testing.expect(!pty.hidesInput());
    for ([_]bool{ true, false }) |hides| {
        try std.testing.expectEqual(@as(usize, 1), pty.write("\n"));
        var tries: usize = 0;
        while (pty.hidesInput() != hides and tries < 50) : (tries += 1) _ = c.usleep(100 * 1000);
        try std.testing.expectEqual(hides, pty.hidesInput());
    }
}

test "login argv0" {
    var buf: [256]u8 = undefined;
    try std.testing.expectEqualStrings("-zsh", std.mem.span(Pty.loginArgv0("/bin/zsh", &buf)));
}

test "the child's environment sets terminal_env and ZDOTDIR once each, over this process's values" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // As when upaa is started from another terminal. Copied, as setenv may free the old string.
    const old: ?[:0]u8 = if (c.getenv("TERM_PROGRAM")) |o|
        try std.fmt.allocPrintSentinel(arena.allocator(), "{s}", .{std.mem.span(o)}, 0)
    else
        null;
    _ = c.setenv("TERM_PROGRAM", "iTerm.app", 1);
    defer _ = if (old) |o| c.setenv("TERM_PROGRAM", o.ptr, 1) else c.unsetenv("TERM_PROGRAM");
    var seen: [Pty.terminal_env.len]usize = @splat(0);
    var zdotdirs: usize = 0;
    for (try Pty.childEnv(arena.allocator(), null, .{ .name = "ZDOTDIR", .value = "/upaa/zsh" }, "")) |entry| {
        const s = std.mem.span(entry.?);
        for (Pty.terminal_env, &seen) |own, *count| {
            if (Pty.isVariable(s, Pty.variableName(own))) {
                try std.testing.expectEqualStrings(own, s);
                count.* += 1;
            }
        }
        if (std.mem.startsWith(u8, s, "ZDOTDIR=")) {
            try std.testing.expectEqualStrings("ZDOTDIR=/upaa/zsh", s);
            zdotdirs += 1;
        }
    }
    for (seen) |count| try std.testing.expectEqual(@as(usize, 1), count);
    try std.testing.expectEqual(@as(usize, 1), zdotdirs);
}

test "fish is pointed at upaa's directory before the user's data directories, which it can put back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Copied, as setenv may free the old string.
    const old: ?[:0]u8 = if (c.getenv("XDG_DATA_DIRS")) |o|
        try std.fmt.allocPrintSentinel(arena.allocator(), "{s}", .{std.mem.span(o)}, 0)
    else
        null;
    defer _ = if (old) |o| c.setenv("XDG_DATA_DIRS", o.ptr, 1) else c.unsetenv("XDG_DATA_DIRS");

    _ = c.unsetenv("XDG_DATA_DIRS");
    const fish = (try Pty.integrationFor(arena.allocator(), "/opt/homebrew/bin/fish", "/upaa")).?;
    try std.testing.expectEqualStrings("/upaa", fish.value);

    _ = c.setenv("XDG_DATA_DIRS", "/mine", 1);
    const env = try Pty.childEnv(arena.allocator(), null, (try Pty.integrationFor(arena.allocator(), "fish", "/upaa")).?, "");
    var found: usize = 0;
    for (env) |entry| {
        const s = std.mem.span(entry.?);
        if (std.mem.eql(u8, s, "XDG_DATA_DIRS=/upaa:/mine") or std.mem.eql(u8, s, "UPAA_XDG_DATA_DIRS=/mine")) found += 1;
        try std.testing.expect(!std.mem.startsWith(u8, s, "XDG_DATA_DIRS=/mine"));
    }
    try std.testing.expectEqual(@as(usize, 2), found);
}
