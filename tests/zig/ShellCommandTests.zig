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

test "an end without a start is no report, as after an empty line or a second end" {
    var command: ShellCommand = .{ .key = key.* };
    try testing.expectEqual(null, command.take(end ++ "0", 1000));
    _ = command.take(run ++ "make", 2000);
    try expectEnded("make", 0, 1000, command.take(end ++ "0", 3000));
    try testing.expectEqual(null, command.take(end ++ "0", 4000));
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

test "each session's key is its own" {
    try testing.expect(!std.mem.eql(u8, &ShellCommand.newKey(), &ShellCommand.newKey()));
}
