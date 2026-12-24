//! The scrollback: scrolling through it, clearing it, and reading it.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const lockedScrollbar = @import("lockedScrollbar.zig").lockedScrollbar;
const Match = Session.Match;

test "scrollback keeps history, and input returns to the live screen" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "seq 1 2000; echo seq-done; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "seq-done", &out);

    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    var bar = lockedScrollbar(self);
    // All 2000 lines are kept, and the view is at the top.
    try std.testing.expect(bar.total >= 2000);
    try std.testing.expectEqual(@as(u64, 0), bar.offset);

    self.write("x");
    bar = lockedScrollbar(self);
    try std.testing.expectEqual(bar.total - bar.len, bar.offset);

    // The scroller dragged to a row puts that row at the top of the view, and the next frame's update says so (#315).
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [1]Match = undefined;
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW, .value = .{ .row = 7 } });
    const update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u64, 7), update.scrollbar.offset);
    try std.testing.expectEqual(bar.total, update.scrollbar.total);
    try std.testing.expectEqual(bar.len, update.scrollbar.len);
}

test "clear erases the scrollback and the screen (#264)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "seq 1 2000; echo seq-done; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "seq-done", &out);

    // Not in the middle of a sequence from the program, which the erase would break.
    self.feed("\x1b[");
    try std.testing.expect(!self.clear(false));
    try std.testing.expect(!self.clear(true));
    self.feed("m");
    try std.testing.expect(self.clear(false));
    try std.testing.expect(self.clear(true));
    const bar = lockedScrollbar(self);
    // Only the screen's rows are left, and none of the output.
    try std.testing.expectEqual(bar.len, bar.total);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "seq-done") == null);
}

test "the shell's clear command leaves nothing in the scrollback (libghostty-vt 1.1)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read _" });
    defer self.destroy();
    for (0..100) |_| self.feed("line\r\n");
    // The command typed at a marked prompt, then what macOS's clear prints while it runs (OSC 133;C).
    self.feed("\x1b]133;A\x07$ \x1b]133;B\x07clear\r\n\x1b]133;C\x07\x1b[3J\x1b[H\x1b[2J");
    const bar = lockedScrollbar(self);
    try std.testing.expectEqual(bar.len, bar.total);
}

test "clear keeps a prompt that is not marked, as bash's, at the top (#275)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'one\\ntwo\\nbash$ '; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "bash$", &out);

    try std.testing.expect(self.clear(true));
    const n = self.plainText(&out) orelse return error.FormatFailed;
    const text = out[0..@min(n, out.len)];
    try std.testing.expect(std.mem.startsWith(u8, text, "bash$"));
    try std.testing.expect(std.mem.indexOf(u8, text, "two") == null);
    self.lock();
    const x = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_X);
    const y = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_Y);
    self.unlock();
    // The cursor stays after the prompt, on the top row.
    try std.testing.expectEqual(@as(u16, "bash$ ".len), x);
    try std.testing.expectEqual(@as(u16, 0), y);
}

test "clear does nothing while a full-screen program shows the alternate screen" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read _" });
    defer self.destroy();
    self.feed("\x1b[?1049h");
    try std.testing.expect(!self.clear(false));
    try std.testing.expect(!self.clear(true));
}

test "plainText gives a line that the screen wrapped as one line, and every other line as its own (#633)" {
    // As wide as the screen.
    const full = "01234567890123456789";
    for ([_]struct { printed: []const u8, text: []const u8 }{
        .{ .printed = full ++ full ++ "\r\nend", .text = full ++ full ++ "\nend" },
        // The start of the line is up in the scrollback, which is left out.
        .{ .printed = "up" ++ full ++ full ++ full, .text = full[18..] ++ full ++ full },
        // A line that ends at the edge, also in a full-screen program, which goes to the next row by itself.
        .{ .printed = full ++ "\r\nend", .text = full ++ "\nend" },
        .{ .printed = "\x1b[?1049h\x1b[H" ++ full ++ "\x1b[2;1Hend", .text = full ++ "\nend" },
    }) |screen| {
        const self = try Session.create(.{ .size = .{ .cols = full.len, .rows = 3 }, .command = "read _" });
        defer self.destroy();
        self.feed(screen.printed);
        var out: [4096]u8 = undefined;
        try std.testing.expectEqualStrings(screen.text, out[0..self.plainText(&out).?]);
    }
}

test "newText joins a wrapped address, keeps a hyperlink's target, next time leaves out what scrolled up before, and then gives nothing" {
    // 20 columns, so the address wraps, and 3 rows, so the first lines go up into the scrollback.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\\\n'; echo upaa-first; read _; echo upaa-second; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "upaa-first", &out);

    var text: [8192]u8 = undefined;
    var n = self.newText(&text);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "https://example.com/a/long/path") != null);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "\x1b]8;;https://example.com/b") != null);

    self.write("\n");
    try waitForText(self, "upaa-second", &out);
    n = self.newText(&text);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "upaa-second") != null);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "long/path") == null);
    // Nothing printed since.
    try std.testing.expectEqual(@as(usize, 0), self.newText(&text));
}

test "history keeps the screen with its colors, cut at a line, and a new session shows it before the shell's output" {
    // The red runs over two lines.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "printf 'upaa-old-1\\n\\033[31mupaa-red\\nupaa-old-3\\033[0m\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "upaa-old-3", &out);

    var screen: [4096]u8 = undefined;
    const n = self.history(&screen);
    // The first line went up into the scrollback, and still comes; the red one keeps its color.
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "upaa-old-1") != null);
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "upaa-red") != null);
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "\x1b[") != null);

    // What does not fit leaves out whole lines from the start, and the line kept is still red.
    const line = std.mem.lastIndexOf(u8, screen[0..std.mem.indexOf(u8, screen[0..n], "upaa-old-3").?], "\r\n").?;
    var short: [4096]u8 = undefined;
    const m = self.history(short[0 .. n - line + 1]);
    const kept = std.mem.indexOf(u8, short[0..m], "upaa-old-3") orelse return error.Missing;
    try std.testing.expect(std.mem.indexOf(u8, short[0..m], "upaa-red") == null);
    // A style other than the reset comes before it.
    try std.testing.expect(std.mem.count(u8, short[0..kept], "\x1b[") > std.mem.count(u8, short[0..kept], "\x1b[0m"));

    const again = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "echo upaa-new; read _", .screen = screen[0..n] });
    defer again.destroy();
    try waitForText(again, "upaa-new", &out);
    const text = again.plainText(&out) orelse return error.FormatFailed;
    const old = std.mem.indexOf(u8, out[0..text], "upaa-old-3") orelse return error.Missing;
    try std.testing.expect(old < std.mem.indexOf(u8, out[0..text], "upaa-new").?);
}
