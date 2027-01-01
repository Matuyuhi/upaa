//! What upaa's zsh and fish startup files report of the shell's commands (ShellCommand.zig).
const std = @import("std");
const ShellCommand = @import("core").ShellCommand;
const testing = std.testing;

const key = "0123456789abcdef0123456789abcdef";
const run = "7385;run=" ++ key ++ ";";
const end = "7385;end=" ++ key ++ ";";

fn expectEnded(typed: []const u8, code: i32, ran_ms: u64, report: ?ShellCommand.Report) !void {
    const ended = (report orelse return error.NoReport).ended;
    try testing.expectEqualStrings(typed, ended.typed);
    try testing.expectEqual(code, ended.code);
    try testing.expectEqual(ran_ms, ended.ran_ms);
}

test "a command's end tells what was typed, its exit code and how long it ran" {
    var command: ShellCommand = .{ .key = key.* };
    for ([_]struct { typed: []const u8, code: i32 }{
        .{ .typed = "zig build test", .code = 1 },
        .{ .typed = "echo a; echo 日本語", .code = 0 },
        .{ .typed = "", .code = 130 },
    }) |case| {
        var buf: [128]u8 = undefined;
        try testing.expectEqual(ShellCommand.Report.started, command.take(try std.fmt.bufPrint(&buf, "{s}{s}", .{ run, case.typed }), 1000).?);
        try expectEnded(case.typed, case.code, 48_000, command.take(try std.fmt.bufPrint(&buf, "{s}{d}", .{ end, case.code }), 49_000));
    }
}

test "an end without a start and with the same code is no report, as after an empty line" {
    var command: ShellCommand = .{ .key = key.* };
    try testing.expectEqual(null, command.take(end ++ "0", 1000));
    _ = command.take(run ++ "make", 2000);
    try expectEnded("make", 0, 1000, command.take(end ++ "0", 3000));
    try testing.expectEqual(null, command.take(end ++ "0", 4000));
}

test "an end without a start, but with another code, is of a line the shell could not read" {
    var command: ShellCommand = .{ .key = key.* };
    // The first prompt's code is of the user's startup files.
    try testing.expectEqual(null, command.take(end ++ "1", 0));
    _ = command.take(run ++ "true", 0);
    try expectEnded("true", 0, 1, command.take(end ++ "0", 1));
    try expectEnded("", 1, 0, command.take(end ++ "1", 2));
    try testing.expectEqual(null, command.take(end ++ "1", 3));
    // Ctrl-C at the prompt.
    try testing.expectEqual(null, command.take(end ++ "130", 4));
}

test "a command that Ctrl-Z stopped has not ended, and what comes next is not its end" {
    var command: ShellCommand = .{ .key = key.* };
    _ = command.take(run ++ "make", 0);
    // 128 and macOS's SIGTSTP; the second is of an empty line, and 130 of Ctrl-C at the prompt.
    for ([_][]const u8{ "146", "146", "130" }) |code| {
        var buf: [128]u8 = undefined;
        try testing.expectEqual(null, command.take(try std.fmt.bufPrint(&buf, "{s}{s}", .{ end, code }), 20_000));
    }
    _ = command.take(run ++ "fg", 40_000);
    try expectEnded("fg", 0, 10_000, command.take(end ++ "0", 50_000));
}

test "a report without the shell's key, cut off or broken changes nothing" {
    var command: ShellCommand = .{ .key = key.* };
    _ = command.take(run ++ "make", 1000);
    const other: [key.len]u8 = comptime @splat('f');
    for ([_][]const u8{
        "",                           "7385;",                         "7385;jobs=12",
        "7385;end=0",                 "7385;end=;0",                   "7385;end=" ++ other ++ ";0",
        "7385;end=" ++ key,           end,                             end ++ "one",
        end ++ "0;1",                 end ++ "99999999999",            "7385;end=" ++ key[1..] ++ ";0",
        "7385;run=;fake",             "7385;run=" ++ other ++ ";fake", "7385;run=" ++ key,
        "7385;run=" ++ key ++ "fake",
    }) |sequence| {
        errdefer std.debug.print("{s}\n", .{sequence});
        try testing.expectEqual(null, command.take(sequence, 2000));
    }
    try expectEnded("make", 2, 9000, command.take(end ++ "2", 10_000));
}

test "of a long line, the start is kept" {
    var command: ShellCommand = .{ .key = key.* };
    const line = "make " ++ @as([1000]u8, @splat('x'));
    _ = command.take(run ++ line, 0);
    const typed = command.take(end ++ "0", 1).?.ended.typed;
    try testing.expect(typed.len < line.len);
    try testing.expect(std.mem.startsWith(u8, line, typed) and std.mem.startsWith(u8, typed, "make x"));
}

test "the ssh agent of the shell is the one reported last, and no longer than a socket's address" {
    var command: ShellCommand = .{ .key = key.* };
    const longest: [104]u8 = @splat('a');
    for ([_][]const u8{ "/tmp/one", "/Library/Group Containers/a;b/agent.sock", "", &longest }) |agent| {
        var buf: [256]u8 = undefined;
        try testing.expectEqual(null, command.take(try std.fmt.bufPrint(&buf, "7385;agent={s};{s}", .{ key, agent }), 0));
        try testing.expectEqualStrings(agent, command.agent[0..command.agent_len]);
    }
    _ = command.take("7385;agent=" ++ key ++ ";" ++ longest ++ "b", 0);
    try testing.expectEqualStrings(&longest, command.agent[0..command.agent_len]);
    _ = command.take("7385;agent=ffffffffffffffffffffffffffffffff;/tmp/other", 0);
    try testing.expectEqualStrings(&longest, command.agent[0..command.agent_len]);
}

test "each session's key is its own" {
    try testing.expect(!std.mem.eql(u8, &ShellCommand.newKey(), &ShellCommand.newKey()));
}
