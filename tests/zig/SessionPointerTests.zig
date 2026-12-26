//! The mouse: selecting, links under the pointer, and the events programs get.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const alloc = std.heap.c_allocator;
const Pointer = Session.Pointer;
const Match = Session.Match;

fn pointerAt(kind: Pointer.Kind, col: u32, row: u32, time_ms: u64) Pointer {
    // A 10 x 20 pixel cell on an 80 x 24 grid, pointing at the middle of the cell.
    return .{
        .kind = kind,
        .x = @floatFromInt(col * 10 + 5),
        .y = @floatFromInt(row * 20 + 10),
        .time_ns = time_ms * std.time.ns_per_ms,
        .repeat_interval_ns = 500 * std.time.ns_per_ms,
        .repeat_distance = 10,
        .cols = 80,
        .rows = 24,
        .cell_width = 10,
        .cell_height = 20,
        .screen_width = 800,
        .screen_height = 480,
    };
}

test "mouse gestures select words, ranges and everything" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'hello world\\nsecond line\\n    indented line\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "indented line", &out);

    try std.testing.expectEqual(@as(?usize, 0), self.selectionText(&out));

    // A double click selects the word under the pointer.
    _ = self.select(pointerAt(.press, 7, 0, 1000));
    _ = self.select(pointerAt(.release, 7, 0, 1000));
    _ = self.select(pointerAt(.press, 7, 0, 1100));
    _ = self.select(pointerAt(.release, 7, 0, 1100));
    try std.testing.expectEqualStrings("world", out[0..self.selectionText(&out).?]);

    // A triple click selects the whole line, its indentation included (libghostty-vt 1.1).
    for (0..3) |click| {
        _ = self.select(pointerAt(.press, 7, 2, 3000 + 100 * click));
        _ = self.select(pointerAt(.release, 7, 2, 3000 + 100 * click));
    }
    try std.testing.expectEqualStrings("    indented line", out[0..self.selectionText(&out).?]);

    // Dragging selects from the press to the pointer, across lines. libghostty-vt includes the cell under the
    // pointer only once the pointer is past its middle, so ending in the middle of cell 6 selects "second".
    _ = self.select(pointerAt(.press, 0, 0, 5000));
    _ = self.select(pointerAt(.drag, 6, 1, 5000));
    _ = self.select(pointerAt(.release, 6, 1, 5000));
    try std.testing.expectEqualStrings("hello world\nsecond", out[0..self.selectionText(&out).?]);

    // A plain click clears the selection.
    _ = self.select(pointerAt(.press, 3, 3, 9000));
    _ = self.select(pointerAt(.release, 3, 3, 9000));
    try std.testing.expectEqual(@as(?usize, 0), self.selectionText(&out));

    self.selectAll();
    const all = out[0..self.selectionText(&out).?];
    try std.testing.expect(std.mem.indexOf(u8, all, "hello world\nsecond line") != null);

    self.selectNone();
    try std.testing.expect(!self.hasSelection());
}

test "a line that the screen wrapped is copied as one line, and every other line as its own (#625)" {
    // As wide as the screen.
    const full = "01234567890123456789";
    for ([_]struct { printed: []const u8, copied: []const u8 }{
        // Wrapped after a space, before a wide character that does not fit in the last cell, and more than once.
        .{ .printed = "aaaaaaaaa bbbbbbbbb ccc\r\nend", .copied = "aaaaaaaaa bbbbbbbbb ccc\nend" },
        .{ .printed = full[0..19] ++ "日本", .copied = full[0..19] ++ "日本" },
        .{ .printed = full ++ full ++ "end", .copied = full ++ full ++ "end" },
        // Up in the scrollback.
        .{ .printed = full ++ "abc\r\n1\r\n2\r\n3\r\n4", .copied = full ++ "abc\n1\n2\n3\n4" },
        // A line that ends at the edge, also in a full-screen program, which goes to the next row by itself.
        .{ .printed = full ++ "\r\nend", .copied = full ++ "\nend" },
        .{ .printed = "\x1b[?1049h\x1b[H" ++ full ++ "\x1b[2;1Hend", .copied = full ++ "\nend" },
    }) |line| {
        const self = try Session.create(.{ .size = .{ .cols = full.len, .rows = 3 }, .command = "read _" });
        defer self.destroy();
        self.feed(line.printed);
        self.selectAll();
        var out: [4096]u8 = undefined;
        try std.testing.expectEqualStrings(line.copied, out[0..self.selectionText(&out).?]);
    }
}

test "a rectangle is copied row by row, also over a line that the screen wrapped (#625)" {
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "read _" });
    defer self.destroy();
    self.feed("aaaaaaaaa bbbbbbbbb ccccccccc");
    for ([_]Pointer.Kind{ .press, .drag, .release }) |kind| {
        const start = kind == .press;
        var pointer = pointerAt(kind, if (start) 0 else 4, if (start) 0 else 1, 1000);
        pointer.cols = 20;
        pointer.rows = 3;
        pointer.rectangle = true;
        _ = self.select(pointer);
    }
    var out: [4096]u8 = undefined;
    // Up to the middle of the fifth cell, which leaves that one out.
    try std.testing.expectEqualStrings("aaaa\ncccc", out[0..self.selectionText(&out).?]);
}

test "lookUpAt gives the selected text under the pointer, or else the word there, and where it begins" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'hello world: again\\nsecond line\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "second line", &out);
    var start: vt.GhosttyPointCoordinate = undefined;

    // The word, without the colon after it, from its first cell.
    try std.testing.expectEqualStrings("world", out[0..self.lookUpAt(pointerAt(.press, 8, 0, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u16, 6), start.x);
    try std.testing.expectEqual(@as(u32, 0), start.y);

    // A selection on one row, dragged backward: all of it when the pointer is on it, from where it begins on screen.
    _ = self.select(pointerAt(.press, 6, 1, 5000));
    _ = self.select(pointerAt(.drag, 0, 1, 5000));
    _ = self.select(pointerAt(.release, 0, 1, 5000));
    const selected = try alloc.dupe(u8, out[0..self.selectionText(&out).?]);
    defer alloc.free(selected);
    try std.testing.expectEqualStrings(selected, out[0..self.lookUpAt(pointerAt(.press, 2, 1, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u32, 1), start.y);
    try std.testing.expect(std.mem.startsWith(u8, "second line"[start.x..], selected));
    // Off the selection, the word there.
    try std.testing.expectEqualStrings("again", out[0..self.lookUpAt(pointerAt(.press, 14, 0, 0), &out, &start)]);
    try std.testing.expect(self.hasSelection());
    // On a selection over two rows, the word there, as one line of text cannot lie over both.
    _ = self.select(pointerAt(.press, 0, 0, 9000));
    _ = self.select(pointerAt(.drag, 6, 1, 9000));
    _ = self.select(pointerAt(.release, 6, 1, 9000));
    try std.testing.expectEqualStrings("hello", out[0..self.lookUpAt(pointerAt(.press, 2, 0, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u16, 0), start.x);
    // Nothing in an empty cell.
    try std.testing.expectEqual(@as(usize, 0), self.lookUpAt(pointerAt(.press, 40, 5, 0), &out, &start));
}

test "linkAt gives a hyperlink's target, or the word under the pointer with a wrapped line joined" {
    // 20 columns, so the address wraps onto the second row.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\ \"quoted\"\\n[a.b](c.d) [::1]\\n'; echo ready; read _" });
    defer self.destroy();
    var at: usize = undefined;
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    try std.testing.expectEqualStrings("https://example.com/a/long/path", out[0..self.linkAt(pointerAt(.press, 2, 1, 0), &out, &at)]);
    try std.testing.expectEqualStrings("https://example.com/a/long/path", out[0..self.linkAt(pointerAt(.press, 6, 0, 0), &out, &at)]);
    try std.testing.expectEqualStrings("see", out[0..self.linkAt(pointerAt(.press, 1, 0, 0), &out, &at)]);
    try std.testing.expectEqualStrings("https://example.com/b", out[0..self.linkAt(pointerAt(.press, 2, 2, 0), &out, &at)]);
    // Not the quote marks around a word.
    try std.testing.expectEqualStrings("quoted", out[0..self.linkAt(pointerAt(.press, 9, 2, 0), &out, &at)]);
    // Of a Markdown link, the text or the target, whichever is clicked.
    try std.testing.expectEqualStrings("a.b", out[0..self.linkAt(pointerAt(.press, 2, 3, 0), &out, &at)]);
    try std.testing.expectEqualStrings("(c.d)", out[0..self.linkAt(pointerAt(.press, 7, 3, 0), &out, &at)]);
    // Not elsewhere, where square brackets can be part of an address.
    try std.testing.expectEqualStrings("[::1]", out[0..self.linkAt(pointerAt(.press, 13, 3, 0), &out, &at)]);
    // Nothing in an empty cell, where at is left alone, and the full length when out is too short.
    at = 7;
    try std.testing.expectEqual(@as(usize, 0), self.linkAt(pointerAt(.press, 15, 4, 0), &out, &at));
    try std.testing.expectEqual(@as(usize, 7), at);
    try std.testing.expectEqual(@as(usize, "https://example.com/b".len), self.linkAt(pointerAt(.press, 2, 2, 0), out[0..0], &at));
}

test "linkAt tells which byte of the word the pointer is on, and underlineLink marks the address there" {
    // Wide characters, two cells and three bytes each, then the same path twice; it wraps after 20 columns.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'x 日本a.js:1,b,a.js:1\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\\\n'; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    var at: usize = undefined;
    try waitForText(self, "ready", &out);

    const word = "日本a.js:1,b,a.js:1";
    const cells = [_]struct { u32, u32, usize }{ .{ 2, 0, 0 }, .{ 4, 0, 3 }, .{ 5, 0, 3 }, .{ 6, 0, 6 }, .{ 19, 0, 19 }, .{ 0, 1, 20 } };
    for (cells) |cell| {
        try std.testing.expectEqualStrings(word, out[0..self.linkAt(pointerAt(.press, cell[0], cell[1], 0), &out, &at)]);
        try std.testing.expectEqual(cell[2], at);
    }
    // All of a hyperlink, and a word that does not fit.
    const target = "https://example.com/b";
    _ = self.linkAt(pointerAt(.press, 2, 2, 0), &out, &at);
    try std.testing.expectEqual(target.len, at);
    _ = self.linkAt(pointerAt(.press, 2, 0, 0), out[0..0], &at);
    try std.testing.expectEqual(word.len, at);

    try std.testing.expect(self.underlineLink(pointerAt(.press, 7, 0, 0), "a.js:1"));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 6, .y = 0 }, .end = .{ .x = 11, .y = 0 } }), self.underlined_link);
    try std.testing.expect(self.underlineLink(pointerAt(.press, 0, 1, 0), "a.js:1"));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 15, .y = 0 }, .end = .{ .x = 0, .y = 1 } }), self.underlined_link);
}

test "linkAt tells the byte under the pointer after a wide character that did not fit at the end of a row" {
    // x and nine wide characters leave the last of the 20 cells empty, which counts as the tenth's, on the next row.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'x日本日本日本日本日本a.js:1\\n'; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    var at: usize = undefined;
    try waitForText(self, "ready", &out);

    const word = "x日本日本日本日本日本a.js:1";
    const cells = [_]struct { u32, u32, usize }{ .{ 18, 0, 25 }, .{ 19, 0, 28 }, .{ 0, 1, 28 }, .{ 2, 1, 31 }, .{ 7, 1, word.len - 1 } };
    for (cells) |cell| {
        try std.testing.expectEqualStrings(word, out[0..self.linkAt(pointerAt(.press, cell[0], cell[1], 0), &out, &at)]);
        try std.testing.expectEqual(cell[2], at);
    }
}

test "underlineLink marks the address under the pointer, across a wrap, in a hyperlink, or within its word" {
    // The same screen as the linkAt test: the address wraps onto the second row.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\ \"quoted\"\\n[a.b](c.d) [::1]\\n'; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    const span = struct {
        fn of(x0: u16, y0: u32, x1: u16, y1: u32) ?Match {
            return .{ .start = .{ .x = x0, .y = y0 }, .end = .{ .x = x1, .y = y1 } };
        }
    }.of;
    try std.testing.expect(self.underlineLink(pointerAt(.press, 6, 0, 0), "https://example.com/a/long/path"));
    try std.testing.expectEqual(span(4, 0, 14, 1), self.underlined_link);
    // The same again changes nothing.
    try std.testing.expect(!self.underlineLink(pointerAt(.press, 2, 1, 0), "https://example.com/a/long/path"));
    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 2, 0), "https://example.com/b"));
    try std.testing.expectEqual(span(0, 2, 4, 2), self.underlined_link);
    // All of the hyperlink, whatever part of its target the address is.
    try std.testing.expect(!self.underlineLink(pointerAt(.press, 1, 2, 0), "example.com"));
    // Only the address, not the parentheses of a Markdown link around it.
    try std.testing.expect(self.underlineLink(pointerAt(.press, 7, 3, 0), "c.d"));
    try std.testing.expectEqual(span(6, 3, 8, 3), self.underlined_link);
    // An address that is not there, and no pointer, take it off.
    try std.testing.expect(self.underlineLink(pointerAt(.press, 1, 0, 0), "c.d"));
    try std.testing.expectEqual(@as(?Match, null), self.underlined_link);
    _ = self.underlineLink(pointerAt(.press, 6, 0, 0), "https://example.com/a/long/path");
    try std.testing.expect(self.underlineLink(null, ""));
    try std.testing.expectEqual(@as(?Match, null), self.underlined_link);
}

test "underlineLink marks an address next to where a wide character did not fit at the end of a row (#685)" {
    // On 20 columns, each leaves the last cell of the first row empty.
    const wide = "x日本日本日本日本日本a.js:1";
    for ([_]struct { printed: []const u8, address: []const u8, pointer: [2]u32, span: Match }{
        .{ .printed = wide, .address = "a.js:1", .pointer = .{ 3, 1 }, .span = .{ .start = .{ .x = 2, .y = 1 }, .end = .{ .x = 7, .y = 1 } } },
        .{ .printed = "aa.js:1日本日本日本日本", .address = "aa.js:1", .pointer = .{ 3, 0 }, .span = .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 6, .y = 0 } } },
        // From the wide character on, and up to the one before the empty cell.
        .{ .printed = wide, .address = "本a.js:1", .pointer = .{ 3, 1 }, .span = .{ .start = .{ .x = 0, .y = 1 }, .end = .{ .x = 7, .y = 1 } } },
        .{ .printed = wide, .address = "x日本日本日本日本日", .pointer = .{ 3, 0 }, .span = .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 18, .y = 0 } } },
        // All of it, over the empty cell.
        .{ .printed = wide, .address = wide, .pointer = .{ 3, 0 }, .span = .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 7, .y = 1 } } },
    }) |link| {
        const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "read _" });
        defer self.destroy();
        self.feed(link.printed);
        errdefer std.debug.print("{s} in {s}\n", .{ link.address, link.printed });
        try std.testing.expect(self.underlineLink(pointerAt(.press, link.pointer[0], link.pointer[1], 0), link.address));
        try std.testing.expectEqual(@as(?Match, link.span), self.underlined_link);
    }
}

test "underlineLink marks both cells of an emoji that an address ends with (#698)" {
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "read _" });
    defer self.destroy();
    self.feed("x/❤️ y");
    try std.testing.expect(self.underlineLink(pointerAt(.press, 0, 0, 0), "x/❤️"));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 3, .y = 0 } }), self.underlined_link);
}

test "underlineLink marks the part in view of a long address that runs on above or below the view" {
    // 5020 bytes on 80 columns: rows 0 to 62 of the screen, the last up to column 59, then "ready" and the cursor's
    // row. The view of 6 rows shows rows 59 to 64, so the address starts in the scrollback.
    const zeros: [5000]u8 = @splat('0');
    const address = "https://example.com/" ++ &zeros;
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 6 }, .command = "printf 'https://example.com/%05000d\\n' 0; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 0, 0), address));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 59, .y = 3 } }), self.underlined_link);
    // At the top of the scrollback, the address runs on below the view.
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 0, 0), address));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 79, .y = 5 } }), self.underlined_link);
}

test "mouse events go to programs that ask for them" {
    // Turn on button tracking with SGR encoding, then echo whatever arrives.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?1000h\\033[?1006h'; echo ready; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);
    try std.testing.expect(self.wantsMouse());

    var press = pointerAt(.press, 2, 3, 0);
    press.button = 1;
    self.reportMouse(press);
    // Left button pressed on column 3, row 4 (1-based). The terminal echoes the escape as ^[.
    try waitForText(self, "[<0;3;4M", &out);

    // The wheel up, down, left and right.
    for ([_][]const u8{ "[<64;3;4M", "[<65;3;4M", "[<66;3;4M", "[<67;3;4M" }, 4..) |expected, button| {
        press.button = @intCast(button);
        self.reportMouse(press);
        try waitForText(self, expected, &out);
    }
}

test "the wheel sends up and down keys to a full-screen program that does not ask for the mouse (#310)" {
    // Each step waits for a line, which the terminal echoes with what the wheel sent before it (an escape as ^[).
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo upaa-primary; read _; printf '\\033[?1049h'; echo upaa-alternate; read _; printf '\\033[?1h'; echo upaa-application; read _; printf '\\033[?1007l'; echo upaa-off; read _; printf '\\033[?1007h\\033[?1000h'; echo upaa-mouse; read _; echo upaa-end; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    // On the primary screen it scrolls the view and sends nothing.
    try waitForText(self, "upaa-primary", &out);
    self.wheel(-1);
    self.write("upaa-typed");
    try waitForText(self, "upaa-typed", &out);
    var n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..n], "^[") == null);
    self.write("\n");
    try waitForText(self, "upaa-alternate", &out);

    self.wheel(-2);
    self.wheel(1);
    try waitForText(self, "^[[A^[[A^[[B", &out);
    self.write("\n");
    try waitForText(self, "upaa-application", &out);

    // With the cursor keys in application mode.
    self.wheel(-1);
    self.wheel(1);
    try waitForText(self, "^[OA^[OB", &out);
    self.write("\n");
    try waitForText(self, "upaa-off", &out);

    // Not when the program turned alternate scroll off, or asks for the mouse.
    self.wheel(-1);
    self.write("\n");
    try waitForText(self, "upaa-mouse", &out);
    self.wheel(-1);
    self.write("\n");
    try waitForText(self, "upaa-end", &out);
    n = self.plainText(&out) orelse return error.FormatFailed;
    // Three from the first step, two from the second.
    try std.testing.expectEqual(@as(usize, 5), std.mem.count(u8, out[0..n], "^["));
}

test "a program hears of the pointer's movement as it asked to, once for each cell (#628)" {
    // Clicks only, also drags, and every movement. The terminal echoes what the program gets, an escape as ^[.
    const click = "^[[<0;5;4M";
    const drag = "^[[<32;4;4M";
    for ([_][]const u8{ "1000", "1002", "1003" }, [_][]const u8{ "ready" ++ click, "ready" ++ drag ++ click, "ready^[[<35;3;4M" ++ drag ++ click }) |mode, expected| {
        var command: [64]u8 = undefined;
        const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = try std.fmt.bufPrintSentinel(&command, "printf '\\033[?{s}h\\033[?1006hready'; cat", .{mode}, 0) });
        defer self.destroy();
        var out: [4096]u8 = undefined;
        try waitForText(self, "ready", &out);

        // With no button held: twice in a cell, then past the edge of the pane.
        self.reportMouse(pointerAt(.drag, 2, 3, 0));
        self.reportMouse(pointerAt(.drag, 2, 3, 0));
        var outside = pointerAt(.drag, 0, 3, 0);
        outside.x = -1;
        self.reportMouse(outside);
        // With the left button held.
        for ([_]Pointer{ pointerAt(.drag, 3, 3, 0), pointerAt(.press, 4, 3, 0) }) |p| {
            var left = p;
            left.button = 1;
            self.reportMouse(left);
        }
        try waitForText(self, expected, &out);
    }
}
