//! Taking a line typed for the user out of the output, where the terminal showed it (TypedEcho.zig).
const std = @import("std");
const TypedEcho = @import("core").TypedEcho;

const line = "ls -l\r";

/// What is left of each of the outputs that come one after another once the line is typed. echoes: whether the terminal
/// still shows what it gets as the output is read.
fn expectLeft(steps: []const struct { output: []const u8, echoes: bool = true, left: []const u8 }) !void {
    var echo: TypedEcho = .{};
    defer echo.deinit();
    echo.expect(line);
    for (steps) |step| {
        var buf: [64]u8 = undefined;
        @memcpy(buf[0..step.output.len], step.output);
        try std.testing.expectEqualStrings(step.left, echo.takeFrom(buf[0..step.output.len], step.echoes));
    }
}

test "the line goes, and what is around it stays" {
    try expectLeft(&.{.{ .output = "ls -l\r\n", .left = "" }});
    try expectLeft(&.{.{ .output = "hello\r\nls -l\r\nbye", .left = "hello\r\nbye" }});
    // The shell may have started by the time it is read.
    try expectLeft(&.{.{ .output = "ls -l\r\n$ ", .echoes = false, .left = "$ " }});
}

test "only the terminal's line goes, not the shell's" {
    try expectLeft(&.{.{ .output = "ls -l\r\n$ ls -l\r\n", .left = "$ ls -l\r\n" }});
    try expectLeft(&.{ .{ .output = "ls -l\r\n", .left = "" }, .{ .output = "ls -l\r\n", .left = "ls -l\r\n" } });
}

test "the line is waited for only until the shell shows what is typed itself" {
    try expectLeft(&.{ .{ .output = "hello\r\n", .left = "hello\r\n" }, .{ .output = "ls -l\r\n", .left = "" } });
    try expectLeft(&.{ .{ .output = "$ ", .echoes = false, .left = "$ " }, .{ .output = "ls -l\r\n", .left = "ls -l\r\n" } });
}

test "several lines go together" {
    var echo: TypedEcho = .{};
    defer echo.deinit();
    echo.expect("cd /\nls\r");
    var output = "hello\r\ncd /\r\nls\r\nbye".*;
    try std.testing.expectEqualStrings("hello\r\nbye", echo.takeFrom(&output, true));
}

test "output that has only a part of the line stays" {
    try expectLeft(&.{ .{ .output = "", .left = "" }, .{ .output = "ls", .left = "ls" }, .{ .output = " -l\r\n", .left = " -l\r\n" } });
}

test "nothing goes when no line was typed" {
    var echo: TypedEcho = .{};
    var output = "ls -l\r\n".*;
    try std.testing.expectEqualStrings("ls -l\r\n", echo.takeFrom(&output, true));
}
