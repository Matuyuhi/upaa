//! What the shell's last command printed (#702), from the reports that upaa's startup files send around it. The session's
//! program prints nothing: the tests feed the terminal what a shell and its commands would.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const testing = std.testing;

const cols = 20;
const rows = 6;

fn create() !*Session {
    return Session.create(.{ .size = .{ .cols = cols, .rows = rows }, .command = "read _" });
}

/// A marked prompt, and a command that starts at it, as zsh sends them.
fn start(self: *Session, typed: []const u8) void {
    startAt(self, "$ ", typed);
}

fn startAt(self: *Session, prompt: []const u8, typed: []const u8) void {
    var buf: [1024]u8 = undefined;
    self.feed(std.fmt.bufPrint(&buf, "\x1b]133;A\x07{s}\x1b]133;B\x07x\r\n", .{prompt}) catch unreachable);
    self.feed(std.fmt.bufPrint(&buf, "\x1b]7385;run={s};{s}\x07\x1b]133;C\x07", .{ &self.command.key, typed }) catch unreachable);
}

fn end(self: *Session, code: i32) void {
    var buf: [128]u8 = undefined;
    self.feed(std.fmt.bufPrint(&buf, "\x1b]7385;end={s};{d}\x07", .{ &self.command.key, code }) catch unreachable);
}

/// A command that prints printed, and the next prompt.
fn run(self: *Session, printed: []const u8) void {
    start(self, "x");
    self.feed(printed);
    end(self, 0);
    self.feed("$ ");
}

fn expectText(self: *Session, expected: []const u8) !void {
    const output = self.lastOutput() orelse return error.NoOutput;
    var out: [1024]u8 = undefined;
    const n = self.outputText(output.id, &out);
    try testing.expectEqualStrings(expected, std.mem.trim(u8, out[0..@min(n, out.len)], "\n"));
}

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
    run(self, "one\r\n");
    self.feed("\r\n");
    end(self, 0);
    self.feed("$ )\r\nzsh: parse error\r\n");
    end(self, 1);
    self.feed("$ ");
    try expectText(self, "one");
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

test "what comes after the screen was cleared is given from its first line, however long it is" {
    // As "clear; seq 1 5", by xterm's clear, by one that erases from the top on, and by one that erases before it goes there.
    for ([_][]const u8{ "\x1b[H\x1b[2J", "\x1b[H\x1b[J", "\x1b[2J\x1b[H" }) |clear| {
        for ([_]usize{ 1, 3, 5, 12 }) |lines| {
            // With the prompt in the first row, and with an output and its prompt above it.
            for ([_][]const u8{ "", "old\r\nold\r\n" }) |before| {
                const self = try create();
                defer self.destroy();
                self.feed(before);
                start(self, "x");
                self.feed(clear);
                var expected: [64]u8 = undefined;
                var len: usize = 0;
                for (1..lines + 1) |number| {
                    const line = std.fmt.bufPrint(expected[len..], "{d}\n", .{number}) catch unreachable;
                    self.feed(line[0 .. line.len - 1]);
                    self.feed("\r\n");
                    len += line.len;
                }
                end(self, 0);
                errdefer std.debug.print("{d} lines after {d} bytes\n", .{ lines, before.len });
                try expectText(self, expected[0 .. len - 1]);
            }
        }
    }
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
    startAt(self, "$ \x1b[12Cmain\r\x1b[2C", "x");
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
