//! What the shell's last command printed (#702), from the reports that upaa's startup files send around it.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const testing = std.testing;

const shell = @import("ReportedShell.zig");
const cols = shell.cols;
const rows = shell.rows;
const create = shell.create;
const start = shell.start;
const end = shell.end;
const run = shell.run;
const expectText = shell.expectText;

test "the output is between its command and the next prompt, with the command's line and exit code" {
    const self = try create();
    defer self.destroy();
    self.feed("before\r\n");
    start(self, "zig build");
    self.feed("one\r\n\r\n  two\r\n");
    end(self, 3);
    self.feed("$ next");
    try expectText(self, "one\n\n  two");
    const output = self.lastOutput().?;
    try testing.expectEqual(2, output.top);
    try testing.expectEqual(3, output.rows);
    try testing.expectEqual(3, output.code);
    try testing.expect(!output.cut and !output.typed_cut);
    var out: [64]u8 = undefined;
    try testing.expectEqualStrings("zig build", out[0..self.outputCommand(output.id, &out)]);
}

test "output that does not end its line stops before what the shell writes after it" {
    const self = try create();
    defer self.destroy();
    const long: [cols + 1]u8 = @splat('a');
    for ([_]usize{ 1, cols - 1, cols, cols + 1 }) |length| {
        const printed = long[0..length];
        start(self, "x");
        self.feed(printed);
        end(self, 0);
        // As zsh does.
        self.feed("%\r\n$ ");
        errdefer std.debug.print("{d} characters\n", .{length});
        try expectText(self, printed);
    }
}

test "a line that the terminal wrapped is one line of the text, at any width" {
    const long = "0123456789abcdefghijklmno";
    const printed = [_][]const u8{ long ++ "\r\nend\r\n", "end\r\n" ++ long };
    const text = [_][]const u8{ long ++ "\nend", "end\n" ++ long };
    for (printed, text) |bytes, expected| {
        const self = try create();
        defer self.destroy();
        run(self, bytes);
        try testing.expectEqual(3, self.lastOutput().?.rows);
        for ([_]u16{ cols, 7, 2 * cols, cols }) |width| {
            self.resize(.{ .cols = width, .rows = rows }, 8, 16);
            errdefer std.debug.print("{d} columns\n", .{width});
            try expectText(self, expected);
        }
    }
}

test "there is no output before the first command, while one runs, and after one that printed nothing" {
    const self = try create();
    defer self.destroy();
    self.feed("one\r\n$ ");
    try testing.expect(self.lastOutput() == null);
    start(self, "sleep 1");
    self.feed("two\r\n");
    try testing.expect(self.lastOutput() == null);
    end(self, 0);
    try expectText(self, "two");
    run(self, "");
    try testing.expect(self.lastOutput() == null);
}

test "an empty line, or one that the shell could not read, leaves the output before it" {
    const self = try create();
    defer self.destroy();
    start(self, "zig build");
    self.feed("one\r\n");
    end(self, 0);
    self.feed("$ \r\n");
    end(self, 0);
    try expectBuild(self);
    self.feed("$ )\r\nzsh: parse error\r\n");
    end(self, 1);
    try expectBuild(self);
    // fish reports such a line as a command without a text.
    start(self, "");
    self.feed("fish: Unexpected ')'\r\n");
    end(self, 127);
    try expectBuild(self);
}

fn expectBuild(self: *Session) !void {
    try expectText(self, "one");
    var out: [64]u8 = undefined;
    const output = self.lastOutput().?;
    try testing.expectEqual(0, output.code);
    try testing.expectEqualStrings("zig build", out[0..self.outputCommand(output.id, &out)]);
}

test "a command that was stopped is no output, nor is what is printed after it" {
    const self = try create();
    defer self.destroy();
    start(self, "vim");
    self.feed("stopped\r\n");
    // zsh's code for Ctrl-Z.
    end(self, 146);
    self.feed("$ )\r\nzsh: parse error\r\n");
    end(self, 1);
    try testing.expect(self.lastOutput() == null);
}

test "a full-screen program leaves no output, and hides the one before it while it shows" {
    const self = try create();
    defer self.destroy();
    run(self, "\x1b[?1049hfull\r\nscreen\x1b[?1049l");
    try testing.expect(self.lastOutput() == null);
    // Killed, so that the shell goes back from its screen after it says that the command ended.
    start(self, "vim");
    self.feed("\x1b[?1049hfull");
    end(self, 137);
    self.feed("\x1b[?1049l$ ");
    try testing.expect(self.lastOutput() == null);

    run(self, "one\r\n");
    self.feed("\x1b[?1049h");
    try testing.expect(self.lastOutput() == null);
    self.feed("\x1b[?1049l");
    try expectText(self, "one");
}

test "clearing the screen takes the output away, but not what was printed after it" {
    const self = try create();
    defer self.destroy();
    for ([_][]const u8{ "1", "2", "3", "4", "5", "6", "7", "8" }) |line| {
        self.feed(line);
        self.feed("\r\n");
    }
    // As clear, and as "clear; ls".
    run(self, "\x1b[3J\x1b[H\x1b[2J");
    try testing.expect(self.lastOutput() == null);
    self.feed("\r\n\r\n");
    run(self, "gone\r\n\x1b[H\x1b[2Jone\r\n");
    try expectText(self, "one");
    // Cmd-K.
    try testing.expect(self.clear(true));
    try testing.expect(self.lastOutput() == null);
}

test "what comes after the screen was cleared is given from its first line, whatever was there before" {
    // As by xterm's clear, by one that erases from the top on, and by one that erases before it goes there.
    const clears = [_][]const u8{ "\x1b[H\x1b[2J", "\x1b[H\x1b[J", "\x1b[2J\x1b[H" };
    // With the prompt in the first row, and at the bottom under other output.
    const olds = [_][]const u8{ "", "old\r\nold\r\nold\r\nold\r\nold\r\nold\r\n" };
    // What the command printed before that. At the bottom it scrolls, the third until the prompt is in the first row.
    const gones = [_][]const u8{ "", "gone\r\n", "Jim\r\ngone\r\ngone\r\ngone\r\n", "\x1b[H\x1b[2Jgone\r\n" };
    const kept = [_]struct { printed: []const u8, text: []const u8 }{
        .{ .printed = "1\r\n", .text = "1" },
        .{ .printed = "1\r\n2\r\n3\r\n4\r\n5\r\n", .text = "1\n2\n3\n4\n5" },
        .{ .printed = "1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n", .text = "1\n2\n3\n4\n5\n6\n7\n8" },
    };
    for (clears) |clear| for (olds) |old| for (gones) |gone| for (kept) |after| {
        const self = try create();
        defer self.destroy();
        self.feed(old);
        start(self, "x");
        self.feed(gone);
        self.feed(clear);
        self.feed(after.printed);
        end(self, 0);
        errdefer std.debug.print("{x} after {d} and {d} bytes\n", .{ clear, old.len, gone.len });
        try expectText(self, after.text);
    };
}

test "a cleared screen is found however what comes is split" {
    const command = "\x1b]133;A\x07$ \x1b]133;B\x07x\r\n\x1b]7385;jobs={s};-1\x07\x1b]7385;run={s};x\x07\x1b]133;C\x07" ++
        "gone\r\n\x1b[H\x1b[2J1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n";
    var buf: [512]u8 = undefined;
    var split: usize = 0;
    while (true) : (split += 1) {
        const self = try create();
        defer self.destroy();
        const bytes = std.fmt.bufPrint(&buf, command, .{ &self.command.key, &self.command.key }) catch unreachable;
        if (split == bytes.len) break;
        var jobs: [64]u8 = undefined;
        self.feed("old\r\nold\r\nold\r\nold\r\nold\r\n");
        self.feed(std.fmt.bufPrint(&jobs, "\x1b]7385;jobs={s};\x07", .{&self.command.key}) catch unreachable);
        // Before its first command, zsh has reported how the one before ended too, and fish only its jobs. fish sends all of it
        // up to the command at once.
        if (split > 0) end(self, 0);
        self.feed(bytes[0..split]);
        self.feed(bytes[split..]);
        end(self, 0);
        errdefer std.debug.print("split after {d} bytes\n", .{split});
        try expectText(self, "1\n2\n3\n4\n5\n6\n7");
    }
}

test "a command that erases only its prompt does not give what is over it" {
    const self = try create();
    defer self.destroy();
    self.feed("old\r\n  old\r\n");
    // Goes up to the line that was typed, and erases from there on.
    run(self, "\x1b[1A\x1b[Jone\r\ntwo\r\n");
    try expectText(self, "one\ntwo");
}

test "what is in the scrollback from before the screen was cleared is given too" {
    const self = try create();
    defer self.destroy();
    self.feed("old\r\nold\r\nold\r\nold\r\nold\r\nold\r\n");
    // The first two of these leave the screen, and the prompt before them.
    run(self, "a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\n\x1b[H\x1b[2Jone\r\n");
    try expectText(self, "a\nb\none");
}

test "the shell's own erasing at its prompt does not move the output" {
    const self = try create();
    defer self.destroy();
    run(self, "one\r\ntwo\r\n");
    self.feed("\r\x1b[J$ \x1b[K");
    try expectText(self, "one\ntwo");
}

test "after a cleared screen, the output keeps its first line at any width" {
    const printed = "aaaaaaaaaaaaaaa\r\nbbbbbbbbbbbbbbb\r\nccccccccccccccc\r\nddddddddddddddd\r\n";
    const self = try create();
    defer self.destroy();
    self.feed("old\r\nold\r\n");
    run(self, "\x1b[H\x1b[2J" ++ printed);
    for ([_]u16{ cols, 4, 2 * cols }) |width| {
        self.resize(.{ .cols = width, .rows = rows }, 8, 16);
        errdefer std.debug.print("{d} columns\n", .{width});
        try expectText(self, "aaaaaaaaaaaaaaa\nbbbbbbbbbbbbbbb\nccccccccccccccc\nddddddddddddddd");
    }
}

test "a prompt's text at the right is not in the output, also when a narrower terminal wraps it" {
    const self = try create();
    defer self.destroy();
    // Drawn past an empty stretch, then back to where the user types, as zsh's RPROMPT.
    shell.startAt(self, "$ \x1b[12Cmain\r\x1b[2C", "x");
    self.feed("one\r\n");
    end(self, 0);
    for ([_]u16{ cols, 10, 5, cols }) |width| {
        self.resize(.{ .cols = width, .rows = rows }, 8, 16);
        errdefer std.debug.print("{d} columns\n", .{width});
        try expectText(self, "one");
    }
}

test "the output's rows are counted from the view's top, wherever it is scrolled to" {
    const self = try create();
    defer self.destroy();
    run(self, "1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n");
    // The prompt before it, 8 lines and the prompt after it, of which the last 6 are in view.
    try testing.expectEqual(-3, self.lastOutput().?.top);
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    try testing.expectEqual(1, self.lastOutput().?.top);
    try testing.expectEqual(8, self.lastOutput().?.rows);
}

test "of output that is too long, the last rows are given" {
    const self = try create();
    defer self.destroy();
    start(self, "seq 1 6000");
    var line: [8]u8 = undefined;
    for (1..6001) |number| self.feed(std.fmt.bufPrint(&line, "{d}\r\n", .{number}) catch unreachable);
    end(self, 0);
    const output = self.lastOutput().?;
    try testing.expectEqual(6000, output.rows);
    try testing.expect(output.cut);
    const out = try testing.allocator.alloc(u8, 64 * 1024);
    defer testing.allocator.free(out);
    const text = std.mem.trim(u8, out[0..self.outputText(output.id, out)], "\n");
    try testing.expect(std.mem.startsWith(u8, text, "1001\n1002\n"));
    try testing.expect(std.mem.endsWith(u8, text, "\n5999\n6000"));
}

test "the text and the command's line are only of the output asked for" {
    const self = try create();
    defer self.destroy();
    run(self, "one\r\n");
    const first = self.lastOutput().?;
    run(self, "two\r\n");
    try testing.expect(self.lastOutput().?.id != first.id);
    var out: [64]u8 = undefined;
    try testing.expectEqual(0, self.outputText(first.id, &out));
    try testing.expectEqual(0, self.outputCommand(first.id, &out));
}

test "a command's line that is longer than what is kept says so" {
    const self = try create();
    defer self.destroy();
    const typed: [300]u8 = @splat('a');
    start(self, &typed);
    self.feed("one\r\n");
    end(self, 0);
    const output = self.lastOutput().?;
    try testing.expect(output.typed_cut);
    var out: [300]u8 = undefined;
    const n = self.outputCommand(output.id, &out);
    try testing.expect(n > 0 and n < typed.len);
}
