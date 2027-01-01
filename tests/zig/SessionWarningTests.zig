//! The line that upaa writes under a command before it prints anything (#806).
const std = @import("std");
const Session = @import("core").Session;
const testing = std.testing;

const shell = @import("ReportedShell.zig");

const line = "⚠ ed25519 の鍵を使う設定です";

fn create(cols: u16, rows: u16) !*Session {
    return Session.create(.{ .size = .{ .cols = cols, .rows = rows }, .command = "read _" });
}

fn screen(self: *Session, out: []u8) ![]const u8 {
    const n = self.plainText(out) orelse return error.FormatFailed;
    return std.mem.trimEnd(u8, out[0..@min(n, out.len)], "\n ");
}

test "the line comes under the command, over what the command prints, and is not a part of its output" {
    for ([_]u16{ 60, 20, 7 }) |cols| {
        const self = try create(cols, 12);
        defer self.destroy();
        shell.start(self, "ssh prod");
        try testing.expect(self.warn(line));
        self.feed("Last login\r\n");
        shell.end(self, 0);
        errdefer std.debug.print("{d} columns\n", .{cols});
        var out: [1024]u8 = undefined;
        try testing.expectEqualStrings("$ x\n" ++ line ++ "\nLast login", try screen(self, &out));
        try shell.expectText(self, "Last login");
    }
}

test "the line comes too when the command is on the screen's last row" {
    const self = try create(40, 4);
    defer self.destroy();
    self.feed("1\r\n2\r\n3\r\n4\r\n");
    shell.start(self, "ssh prod");
    try testing.expect(self.warn(line));
    self.feed("end");
    var out: [1024]u8 = undefined;
    try testing.expectEqualStrings("4\n$ x\n" ++ line ++ "\nend", try screen(self, &out));
}

test "no line once the command has printed, something was typed for it, or none runs" {
    for ([_][]const u8{ "Last login\r\n", "\r\n", "a", "\x1b[?1049h", "\x1b[", "\x1b[3;1H" }) |printed| {
        const self = try create(40, 12);
        defer self.destroy();
        try testing.expect(!self.warn(line));
        shell.start(self, "ssh prod");
        self.feed(printed);
        errdefer std.debug.print("{f}\n", .{std.ascii.hexEscape(printed, .lower)});
        try testing.expect(!self.warn(line));
        shell.end(self, 0);
        try testing.expect(!self.warn(line));
    }
}

/// What programs on the far side of ssh send, which know nothing of the line.
const far_side = [_][]const u8{
    // zsh and bash go back over the rows of a line they wrapped, to change its start and to draw the prompt again.
    "far $ echo abcdefghijabcdefghijabcdefghij\x1b[1A\r\x1b[6C\x1b[1@X\x1b[1B\rfghij\x1b[K",
    "two\r\nlines $ ls\x1b[1A\r\x1b[Jtwo\r\nlines $ make",
    // vim: the alternate screen, drawn by rows, and back.
    "far $ vim\r\n\x1b[?1049h\x1b[H\x1b[2J\x1b[1;1Hone\x1b[2;1H~\x1b[12;1H-- INSERT --\x1b[?1049l\rfar $ ",
    // tmux: the same with a scrolling region over its last row, and still open.
    "\x1b[?1049h\x1b[H\x1b[2J\x1b[1;11rfar $ a\r\nb\r\n\x1b[r\x1b[12;1H[0] 0:zsh\x1b[2;2H",
    // clear, and what is drawn by rows after it.
    "far $ clear\r\n\x1b[H\x1b[2J\x1b[3Jfar $ \x1b[5;3Hhere",
    // More than fits on the screen.
    "1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n9\r\n10\r\n11\r\n12\r\n13\r\n14\r\nfar $ ",
};

test "what runs on the far side of ssh draws the same under the line as without it, at any width" {
    for (far_side) |bytes| {
        const plain = try create(30, 12);
        defer plain.destroy();
        const warned = try create(30, 12);
        defer warned.destroy();
        for ([_]*Session{ plain, warned }) |self| shell.start(self, "ssh prod");
        try testing.expect(warned.warn("old key"));
        for ([_]*Session{ plain, warned }) |self| self.feed(bytes);
        for ([_]u16{ 30, 18, 50 }) |cols| {
            for ([_]*Session{ plain, warned }) |self| self.resize(.{ .cols = cols, .rows = 12 }, 8, 16);
            errdefer std.debug.print("{d} columns, {f}\n", .{ cols, std.ascii.hexEscape(bytes, .lower) });
            var plain_out: [1024]u8 = undefined;
            var warned_out: [1024]u8 = undefined;
            var without: [1024]u8 = undefined;
            const drawn = try screen(warned, &warned_out);
            const n = std.mem.replacementSize(u8, drawn, "old key\n", "");
            _ = std.mem.replace(u8, drawn, "old key\n", "", &without);
            try testing.expectEqualStrings(try screen(plain, &plain_out), without[0..n]);
        }
    }
}
