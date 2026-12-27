//! What the shell's last command printed when the pane's size changed, or the screen did, while the command ran (#710).
const std = @import("std");
const testing = std.testing;
const shell = @import("ReportedShell.zig");
const cols = shell.cols;
const rows = shell.rows;

const Size = struct { cols: u16 = cols, rows: u16 = rows };
const sizes = [_]Size{ .{ .cols = 9 }, .{ .cols = 4 }, .{ .cols = 2 * cols }, .{ .rows = 3 }, .{ .rows = 2 * rows }, .{ .cols = 9, .rows = 2 * rows } };
const clear = "\x1b[H\x1b[2J";
/// More rows than the smaller sizes have, and lines that the narrower ones wrap.
const long = "aaaaaaaaaaaaaaa\r\nbbbbbbbbbbbbbbb\r\nccccccccccccccc\r\nddddddddddddddd\r\n";
const long_text = "aaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbb\nccccccccccccccc\nddddddddddddddd";

/// Expects this text of a command that prints one part, has the size change, and prints the other, with these lines before
/// its prompt.
fn expectAcross(before: []const u8, prompt: []const u8, first: []const u8, second: []const u8, expected: []const u8) !void {
    for (sizes) |size| {
        const self = try shell.create();
        defer self.destroy();
        self.feed(before);
        shell.startAt(self, prompt, "x");
        self.feed(first);
        self.resize(.{ .cols = size.cols, .rows = size.rows }, 8, 16);
        self.feed(second);
        shell.end(self, 0);
        self.feed("$ ");
        errdefer std.debug.print("{d} columns, {d} rows\n", .{ size.cols, size.rows });
        try shell.expectText(self, expected);
    }
}

test "the output starts under the prompt when the size changes while the command runs (#710)" {
    try expectAcross("old\r\n", "$ ", "one\r\n", "two\r\n", "one\ntwo");
    // Before anything is printed.
    try expectAcross("old\r\n", "$ ", "", "one\r\ntwo\r\n", "one\ntwo");
}

test "a prompt's text at the right is not in the output when the size changes while the command runs (#710)" {
    try expectAcross("old\r\n", "$ \x1b[12Cmain\r\x1b[2C", "one\r\n", "two\r\n", "one\ntwo");
}

test "after a cleared screen, the output keeps its first line when the size changes before the command ends (#710)" {
    try expectAcross("old\r\nold\r\n", "$ ", clear ++ long, "end\r\n", long_text ++ "\nend");
}

test "after a cleared screen, the output keeps its first line when the size changed before the clearing (#710)" {
    // A wider terminal has fewer rows of the old lines over the prompt, a narrower one and a higher one more.
    const two = "0123456789012345678901234\r\n0123456789012345678901234\r\n";
    const old = two ++ two ++ two ++ two;
    try expectAcross(old, "$ ", "", clear ++ "1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n", "1\n2\n3\n4\n5\n6\n7\n8");
    try expectAcross(old, "$ ", "gone\r\n", clear ++ long, long_text);
}

test "after a cleared screen, the output keeps its first line when a higher terminal took the prompt back before (#710)" {
    const self = try shell.create();
    defer self.destroy();
    self.feed("old\r\nold\r\nold\r\nold\r\nold\r\nold\r\nold\r\nold\r\nold\r\n");
    shell.start(self, "x");
    // J, so that the terminal looks for the prompt, which has left the screen.
    self.feed("J\r\ngone\r\ngone\r\ngone\r\ngone\r\ngone\r\ngone\r\nJ\r\n");
    self.resize(.{ .cols = cols, .rows = 2 * rows }, 8, 16);
    self.feed(clear ++ long);
    shell.end(self, 0);
    try shell.expectText(self, long_text);
}

test "output whose start was erased from the scrollback is what is left of it, and says so (#710)" {
    const self = try shell.create();
    defer self.destroy();
    shell.run(self, "1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n\x1b[3J9\r\n");
    try shell.expectText(self, "4\n5\n6\n7\n8\n9");
    try testing.expect(self.lastOutput().?.cut);
}

test "output before and after a full-screen program is one, also when the size changed in that (#710)" {
    try expectAcross("old\r\n", "$ ", "one\r\n\x1b[?1049hfull", "\x1b[?1049ltwo\r\n", "one\ntwo");
    try expectAcross("old\r\n", "$ \x1b[12Cmain\r\x1b[2C", "one\r\n\x1b[?1049hfull", "\x1b[?1049ltwo\r\n", "one\ntwo");
}
