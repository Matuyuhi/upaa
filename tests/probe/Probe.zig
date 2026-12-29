//! Temporary: made-up commands and screens at made-up sizes, to look for what no test covers yet. Not to be merged.
const std = @import("std");
const core = @import("core");
const vt = @import("ghostty");
const shell = @import("ReportedShell.zig");
const Session = core.Session;

const widths = [_]u16{ 4, 7, 9, 13, 20, 33, 40 };
const heights = [_]u16{ 3, 4, 6, 9, 12, 24 };
const clears = [_][]const u8{ "\x1b[H\x1b[2J", "\x1b[H\x1b[2J\x1b[3J", "\x1b[H\x1b[J", "\x1b[2J\x1b[3J\x1b[H", "\x1bc" };
const clear_names = [_][]const u8{ "H2J", "H2J3J", "HJ", "2J3JH", "ESCc" };
/// As upaa's startup files mark it.
const prompt = "\x1b]133;A;redraw=1\x07$ \x1b]133;B\x07";

const Dice = struct {
    state: u64,

    fn below(self: *Dice, n: usize) usize {
        self.state +%= 0x9E3779B97F4A7C15;
        var z = self.state;
        z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
        return @intCast((z ^ (z >> 31)) % n);
    }
};

const Story = struct {
    session: *Session,
    dice: Dice,
    loud: bool,
    expected: [4096]u8 = undefined,
    len: usize = 0,

    fn say(self: *Story, comptime format: []const u8, values: anytype) void {
        if (self.loud) std.debug.print(format, values);
    }

    fn resize(self: *Story, at_prompt: bool) void {
        const width = widths[self.dice.below(widths.len)];
        const height = heights[self.dice.below(heights.len)];
        self.say(" {d}x{d}", .{ width, height });
        self.session.resize(.{ .cols = width, .rows = height }, 8, 16);
        // As zsh draws its prompt again.
        if (at_prompt) self.session.feed("\r\x1b[J" ++ prompt);
    }

    fn print(self: *Story, bytes: []const u8) void {
        @memcpy(self.expected[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
        self.session.feed(bytes);
    }

    fn isRight(self: *Story) bool {
        const expected = std.mem.trim(u8, self.expected[0..self.len], "\n");
        var out: [8192]u8 = undefined;
        var got: []const u8 = "";
        var cut = false;
        if (self.session.lastOutput()) |output| {
            const n = self.session.outputText(output.id, &out);
            got = std.mem.trim(u8, out[0..@min(n, out.len)], "\n");
            cut = output.cut;
        }
        if (std.mem.eql(u8, got, expected) and !cut) return true;
        self.say("\n expected [{s}]\n got [{s}] cut {}\n", .{ expected, got, cut });
        return false;
    }
};

/// Whether the output is what was printed.
fn tell(seed: u64, loud: bool) !bool {
    const session = try shell.create();
    defer session.destroy();
    var story: Story = .{ .session = session, .dice = .{ .state = seed }, .loud = loud };
    var buf: [512]u8 = undefined;
    const old = story.dice.below(9);
    story.say(" {d} old", .{old});
    for (0..old) |_| session.feed("an old line\r\n");
    session.feed(std.fmt.bufPrint(&buf, "\x1b]7385;jobs={s};\x07", .{&session.command.key}) catch unreachable);
    session.feed(prompt);
    while (story.dice.below(3) == 0) story.resize(true);
    story.say(" run", .{});
    session.feed("x\r\n");
    session.feed(std.fmt.bufPrint(&buf, "\x1b]7385;jobs={s};-1\x07\x1b]7385;run={s};x\x07\x1b]133;C\x07", .{ &session.command.key, &session.command.key }) catch unreachable);
    var printed = false;
    for (0..story.dice.below(7)) |index| switch (story.dice.below(6)) {
        0, 1 => story.resize(false),
        2 => if (!printed) {
            const which = story.dice.below(clears.len);
            story.say(" {s}", .{clear_names[which]});
            session.feed(clears[which]);
        },
        else => {
            const length = story.dice.below(45);
            story.say(" print {d}", .{length});
            const all: [45]u8 = @splat(@as(u8, @intCast('a' + index)));
            // The terminal ends a line with both, its text with one.
            story.print(all[0..length]);
            session.feed("\r\n");
            story.expected[story.len] = '\n';
            story.len += 1;
            printed = true;
        },
    };
    if (story.dice.below(4) == 0) {
        story.say(" tail", .{});
        story.print("tail");
        shell.end(session, 0);
        session.feed("%\r\n");
    } else shell.end(session, 0);
    session.feed(prompt);
    story.say(" end", .{});
    if (!story.isRight()) return false;
    for (0..story.dice.below(4)) |_| {
        story.resize(true);
        if (!story.isRight()) return false;
    }
    return true;
}

test "probe outputs" {
    const count = 1000;
    var wrong: usize = 0;
    for (0..count) |seed| {
        if (try tell(seed, false)) continue;
        wrong += 1;
        if (wrong > 25) continue;
        std.debug.print("seed {d}:", .{seed});
        _ = try tell(seed, true);
    }
    std.debug.print("{d} of {d} outputs wrong\n", .{ wrong, count });
    try std.testing.expect(wrong == 0);
}

const pieces = [_][]const u8{
    "a", "bc", "あ", "いう", "😀", "e\u{301}", "👨‍👩‍👧", "❤️", " ", "  ", "\r\n", "\t", "\x1b[31md\x1b[m", "\x1b[1;4mえ\x1b[m", "word", "ｶﾞ", "\x1b[2C",
};

fn trimmed(text: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const kept = std.mem.trimEnd(u8, line, " ");
        @memcpy(out[n..][0..kept.len], kept);
        n += kept.len;
        out[n] = '\n';
        n += 1;
    }
    return std.mem.trim(u8, out[0..n], "\n");
}

/// Whether VoiceOver gets the text that upaa read prints, and each cell a place in it that no cell before is after.
fn show(seed: u64, loud: bool) !bool {
    const session = try shell.create();
    defer session.destroy();
    var dice: Dice = .{ .state = seed };
    const width = widths[dice.below(widths.len)];
    const height = heights[dice.below(heights.len)];
    if (loud) std.debug.print(" {d}x{d}", .{ width, height });
    session.resize(.{ .cols = width, .rows = height }, 8, 16);
    for (0..dice.below(40)) |_| {
        const piece = pieces[dice.below(pieces.len)];
        if (loud) std.debug.print(" {any}", .{piece});
        session.feed(piece);
    }
    var state: vt.GhosttyRenderState = null;
    try std.testing.expect(vt.ghostty_render_state_new(null, &state) == vt.GHOSTTY_SUCCESS);
    defer vt.ghostty_render_state_free(state);
    var frame = try core.Frame.init();
    defer frame.deinit();
    _ = session.updateRenderState(state, &.{}) orelse return error.NoState;
    var units: [8192]u16 = undefined;
    var starts: [1024]u32 = undefined;
    const info: core.ScreenText = .read(&frame, state, &units, &starts);
    var utf8: [16384]u8 = undefined;
    const text = utf8[0..try std.unicode.utf16LeToUtf8(&utf8, units[0..info.len])];
    var plain: [16384]u8 = undefined;
    const n = session.plainText(&plain) orelse return error.NoText;
    var one: [16384]u8 = undefined;
    var other: [16384]u8 = undefined;
    const heard = trimmed(text, &one);
    const read = trimmed(plain[0..@min(n, plain.len)], &other);
    var last: u32 = 0;
    for (starts[0 .. @as(usize, width) * height]) |start| {
        if (start < last or start > info.len) {
            if (loud) std.debug.print("\n place {d} after {d} of {d}\n", .{ start, last, info.len });
            return false;
        }
        last = start;
    }
    if (std.mem.eql(u8, heard, read)) return true;
    if (loud) std.debug.print("\n heard [{s}]\n read [{s}]\n", .{ heard, read });
    return false;
}

test "probe screens" {
    const count = 600;
    var wrong: usize = 0;
    for (0..count) |seed| {
        if (try show(seed, false)) continue;
        wrong += 1;
        if (wrong > 12) continue;
        std.debug.print("seed {d}:", .{seed});
        _ = try show(seed, true);
    }
    std.debug.print("{d} of {d} screens wrong\n", .{ wrong, count });
    try std.testing.expect(wrong == 0);
}
