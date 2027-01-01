//! What a command has printed while it still runs (#809), from the reports that upaa's startup files send around it.
const std = @import("std");
const Session = @import("core").Session;
const testing = std.testing;

const shell = @import("ReportedShell.zig");
const cols = shell.cols;
const rows = shell.rows;
const create = shell.create;
const start = shell.start;
const end = shell.end;
const expectTextSoFar = shell.expectTextSoFar;

test "what a command has printed so far is given while it runs, and its whole output under the same id once it ends" {
    const self = try create();
    defer self.destroy();
    start(self, "x");
    self.feed("before\r\n");
    end(self, 0);
    const before = self.lastOutput().?;
    start(self, "npm run dev");
    self.feed("one\r\n");
    try expectTextSoFar(self, "one");
    self.feed("\r\n  two");
    try expectTextSoFar(self, "one\n\n  two");
    const output = self.outputSoFar().?;
    try testing.expectEqual(3, output.top);
    try testing.expectEqual(3, output.rows);
    try testing.expect(!output.cut and !output.typed_cut);
    try testing.expect(output.id != before.id);
    var out: [64]u8 = undefined;
    try testing.expectEqualStrings("npm run dev", out[0..self.outputCommand(output.id, &out)]);
    try testing.expectEqual(0, self.outputText(before.id, &out));
    try testing.expectEqual(0, self.outputCommand(before.id, &out));

    self.feed("\r\nthree\r\n");
    end(self, 0);
    try testing.expect(self.outputSoFar() == null);
    try testing.expectEqual(output.id, self.lastOutput().?.id);
    try shell.expectText(self, "one\n\n  two\nthree");
}

test "there is no output so far at a prompt, before something is printed, and after the command was stopped" {
    const self = try create();
    defer self.destroy();
    self.feed("one\r\n$ ");
    try testing.expect(self.outputSoFar() == null);
    start(self, "make");
    try testing.expect(self.outputSoFar() == null);
    self.feed("\r\n");
    try testing.expect(self.outputSoFar() == null);
    self.feed("two\r\n");
    try expectTextSoFar(self, "two");
    // zsh's code for Ctrl-Z.
    end(self, 146);
    self.feed("$ ");
    try testing.expect(self.outputSoFar() == null);
    // fg goes on with it, as a command of its own.
    start(self, "fg");
    self.feed("three\r\n");
    try expectTextSoFar(self, "three");
}

test "a full-screen program hides what was printed before it, and leaves it there" {
    const self = try create();
    defer self.destroy();
    start(self, "x");
    self.feed("one\r\n\x1b[?1049h\x1b[Hfull");
    try testing.expect(self.outputSoFar() == null);
    self.feed("\x1b[?1049l");
    try expectTextSoFar(self, "one");
}

test "lines that are drawn again are given as they are now, also those under the cursor" {
    const self = try create();
    defer self.destroy();
    start(self, "docker compose pull");
    self.feed("10%\r20%");
    try expectTextSoFar(self, "20%");
    // Three lines, which the program goes back up to after it has drawn them.
    self.feed("\r\x1b[Ka 1\r\nb 1\r\nc 1\x1b[2A\r");
    try expectTextSoFar(self, "a 1\nb 1\nc 1");
    self.feed("a 2\x1b[1B\rb 2\x1b[1A\r");
    try expectTextSoFar(self, "a 2\nb 2\nc 1");
}

test "after the program cleared the screen, what it drew since is given" {
    // As by clear, vite, tsc --watch (a full reset) and jest --watch (the scrollback too).
    const clears = [_][]const u8{ "\x1b[H\x1b[2J", "\x1b[H\x1b[J", "\x1bc", "\x1b[2J\x1b[3J\x1b[H" };
    // Above the output, so that the prompt is in the screen's first row, and further down.
    const olds = [_][]const u8{ "", "old\r\nold\r\n" };
    for (clears) |clear| for (olds) |old| {
        const self = try create();
        defer self.destroy();
        self.feed(old);
        start(self, "x");
        self.feed("gone\r\n");
        self.feed(clear);
        errdefer std.debug.print("{x} after {d} bytes\n", .{ clear, old.len });
        try testing.expect(self.outputSoFar() == null);
        self.feed("one\r\ntwo\r\n");
        try expectTextSoFar(self, "one\ntwo");
    };
}

test "after Cmd-K, what the command prints from then on is given" {
    const self = try create();
    defer self.destroy();
    start(self, "x");
    self.feed("one\r\ntwo\r\n");
    try testing.expect(self.clear(true));
    try testing.expect(self.outputSoFar() == null);
    self.feed("three\r\n");
    try expectTextSoFar(self, "three");
}

test "of a command that has printed too much, the last rows are given" {
    const self = try create();
    defer self.destroy();
    start(self, "seq 1 6000");
    var line: [8]u8 = undefined;
    for (1..6001) |number| self.feed(std.fmt.bufPrint(&line, "{d}\r\n", .{number}) catch unreachable);
    const output = self.outputSoFar().?;
    try testing.expectEqual(6000, output.rows);
    // The cursor's row is under them.
    try testing.expectEqual(@as(i64, rows) - 1 - 6000, output.top);
    try testing.expect(output.cut);
    const out = try testing.allocator.alloc(u8, 64 * 1024);
    defer testing.allocator.free(out);
    const text = std.mem.trim(u8, out[0..self.outputText(output.id, out)], "\n");
    try testing.expect(std.mem.startsWith(u8, text, "1001\n1002\n"));
    try testing.expect(std.mem.endsWith(u8, text, "\n5999\n6000"));
}

test "what was printed so far stays the same at any size" {
    const self = try create();
    defer self.destroy();
    self.feed("old\r\n");
    start(self, "x");
    self.feed("aaaaaaaaaaaaaaa\r\nbbbbbbbbbbbbbbb\r\nccccccccccccccc");
    for ([_]struct { cols: u16, rows: u16 }{
        .{ .cols = 9, .rows = rows }, .{ .cols = 4, .rows = 3 }, .{ .cols = 2 * cols, .rows = 2 * rows }, .{ .cols = cols, .rows = rows },
    }) |size| {
        self.resize(.{ .cols = size.cols, .rows = size.rows }, 8, 16);
        errdefer std.debug.print("{d} columns, {d} rows\n", .{ size.cols, size.rows });
        try expectTextSoFar(self, "aaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbb\nccccccccccccccc");
    }
}

test "over ssh, all of the session so far is given, whatever the shell there marks and reports" {
    const self = try create();
    defer self.destroy();
    start(self, "ssh host");
    const far = "\x1b]133;A\x07far$ \x1b]133;B\x07ls\r\n\x1b]7385;run=other;ls\x07\x1b]133;C\x07one\r\n\x1b]7385;end=other;0\x07\x1b]133;D;0\x07";
    self.feed(far ++ "\x1b]133;A\x07far$ \x1b]133;B\x07");
    try expectTextSoFar(self, "far$ ls\none\nfar$");
}
