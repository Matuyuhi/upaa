//! The axolotl drawn faintly behind the terminal text. It only fills cells that show nothing (no glyph, which
//! includes spaces) and keep the default background, so text and colored backgrounds cover it.
//! The pictures are braille text with 24-bit colors (mascot/*.ans), made with the drawing tool on the art branch. Over a
//! light background, each dot's color has its lightness turned over and is lifted toward white, so the picture reads as
//! the same one, inverted, with the eyes and mouth still gaps.
//! On the hour the app has it say the time (say), in a bubble of the same dots left of the picture (#262), and when a
//! program's copy arrives, that it did (#320).
const Mascot = @This();

const std = @import("std");
const Atlas = @import("../font/Atlas.zig");
const Face = @import("../font/Face.zig");
const Cell = @import("Cell.zig").Cell;
const Frame = @import("Frame.zig");

pub const width = 39;
pub const height = 18;
/// Columns between the picture and the right edge. The bottom of the picture (the body) is cut off by the bottom edge.
const right_margin = 2;
/// The whole that the strengths are parts of.
const parts = 20;
/// How much of the picture's color shows over a dark background, out of parts.
const strength = 7;
/// The same for the turned pictures over a light background: more, so the gaps for the eyes and mouth stand out.
const light_strength = 12;
/// How far each turned color moves toward white, out of parts, so the body's dark side is not much darker than the rest.
const lift = 9;

/// How long the speech bubble stays after the mascot speaks (#262).
const bubble_ms = 8_000;
/// The most bytes the bubble holds. Longer words are cut at the last whole character.
pub const said_max = 128;
/// Rows of the bubble: its top, the line of text, its bottom. The tail reaches one row further down.
const bubble_rows = 3;
/// Columns between the bubble's sides and its text.
const bubble_pad = 3;
/// Columns between the bubble and the picture.
const bubble_gap = 1;
/// The color of the bubble's dots and words, the commonest in the pictures (mascot/*.ans), turned like them over a
/// light background.
const bubble_color = [3]u8{ 184, 178, 208 };
/// How much of the words' color shows, out of parts: more than the dots', so they can be read.
const words_strength = 17;
/// Where the tail leaves the bubble's bottom, in dots left of its right side, and how far its tip is right of and below
/// that side (dots: two per cell across, four down).
const tail_from = 7;
const tail_to = 3;
const tail_tip = .{ .x = 5, .y = 6 };
/// The cells the tail takes right of the bubble.
const tail_cols = 3;
/// Braille dots in a cell: two across and four down, the last row of four being the bottom pair.
const dots_across = 2;
const dots_down = 4;
/// Where the outline runs, in dots from the top and from the bottom of the bubble's cells.
const outline_top = 2;
const outline_bottom = 3;

/// When the greeting started (milliseconds on the monotonic clock).
greeted_ms: u64,
/// When something last happened in the pane (output, a key, a click). The idle loop stops rest_after_ms later.
woke_ms: u64,
/// What the mascot said last (UTF-8), shown in a bubble for bubble_ms from said_ms.
said: [said_max]u8 = undefined,
said_len: usize = 0,
said_ms: u64 = 0,

/// One cell of a picture: the braille dots that are set (the low byte of U+28xx, 0 for none) and their color.
const Dot = struct { bits: u8 = 0, color: [3]u8 = .{ 0, 0, 0 } };
const Picture = [height][width]Dot;

const Pose = enum { closed, half, open, wide, settle, blink, gill_a, gill_b };
/// In the order of Pose.
const files = [_][]const u8{ "mouth-closed", "mouth-half", "mouth-open", "mouth-wide", "settle", "blink", "idle-gill-a", "idle-gill-b" };

const pictures = blk: {
    @setEvalBranchQuota(10_000_000);
    var out: [files.len]Picture = undefined;
    for (files, &out) |name, *picture| picture.* = parse(@embedFile("mascot/" ++ name ++ ".ans"));
    break :blk out;
};

/// The pictures for a light background: the same dots, each color with its lightness turned over and lifted toward white.
const light_pictures = blk: {
    @setEvalBranchQuota(10_000_000);
    var out = pictures;
    for (&out) |*picture| for (picture) |*line| for (line) |*dot| {
        dot.color = lifted(turned(dot.color));
    };
    break :blk out;
};

/// The color moved lift parts (out of parts) of the way to white.
fn lifted(color: [3]u8) [3]u8 {
    var out: [3]u8 = undefined;
    for (color, &out) |c, *o| o.* = @intCast(@as(i32, c) + @divTrunc((255 - @as(i32, c)) * lift, parts));
    return out;
}

/// The color with its lightness turned over (light becomes dark), keeping its hue and saturation: every channel moves
/// by the same amount, so the brightest becomes 255 minus the darkest.
fn turned(color: [3]u8) [3]u8 {
    const shift = 255 - @as(i32, std.mem.max(u8, &color)) - std.mem.min(u8, &color);
    var out: [3]u8 = undefined;
    for (color, &out) |c, *o| o.* = @intCast(@as(i32, c) + shift);
    return out;
}

const Step = struct { pose: Pose, ms: u32 };

/// Opens the mouth wide and closes it. Played at startup and when the picture is clicked.
const greeting = [_]Step{
    .{ .pose = .closed, .ms = 600 }, .{ .pose = .half, .ms = 60 },   .{ .pose = .open, .ms = 60 },
    .{ .pose = .wide, .ms = 280 },   .{ .pose = .open, .ms = 70 },   .{ .pose = .half, .ms = 70 },
    .{ .pose = .settle, .ms = 90 },  .{ .pose = .closed, .ms = 500 },
};

/// Repeated after the greeting: the gills sway, and now and then it blinks.
const idle = [_]Step{
    .{ .pose = .gill_a, .ms = 380 }, .{ .pose = .closed, .ms = 380 }, .{ .pose = .gill_b, .ms = 380 },
    .{ .pose = .closed, .ms = 380 }, .{ .pose = .blink, .ms = 110 },  .{ .pose = .closed, .ms = 400 },
    .{ .pose = .gill_a, .ms = 380 }, .{ .pose = .closed, .ms = 380 }, .{ .pose = .gill_b, .ms = 380 },
    .{ .pose = .closed, .ms = 600 },
};

/// After this long with nothing happening, the idle loop stops at the end of a loop, and the picture rests with its
/// mouth closed until something happens, so nothing is drawn meanwhile.
const rest_after_ms = 30_000;

pub fn init(now_ms: u64) Mascot {
    return .{ .greeted_ms = now_ms, .woke_ms = now_ms };
}

/// Something happened in the pane: the idle loop goes on (again) for rest_after_ms.
pub fn wake(m: *Mascot, now_ms: u64) void {
    m.woke_ms = now_ms;
}

/// Plays the greeting again, starting with the mouth opening.
pub fn poke(m: *Mascot, now_ms: u64) void {
    m.greeted_ms = now_ms -| greeting[0].ms;
    m.woke_ms = now_ms;
}

/// Shows words in a bubble beside the picture for a while, and opens the mouth as in the greeting.
pub fn say(m: *Mascot, words: []const u8, now_ms: u64) void {
    var len = @min(words.len, said_max);
    // Back to the start of a character, so a cut does not split one.
    if (len < words.len) while (len > 0 and words[len] & 0xC0 == 0x80) : (len -= 1) {};
    @memcpy(m.said[0..len], words[0..len]);
    m.said_len = len;
    m.said_ms = now_ms;
    m.poke(now_ms);
}

/// Whether the cell (col, row) is inside the picture on a cols x rows screen.
pub fn covers(cols: u16, rows: u16, col: i32, row: i32) bool {
    const top = origin(cols, rows);
    return col >= top.col and col < top.col + width and row >= top.row and row < rows;
}

/// Draws the picture for now_ms into the blank cells of a whole screen (cols x rows cells, row by row).
/// Returns the milliseconds until the picture changes, or 0 if it rests or none of it is visible.
pub fn draw(m: Mascot, cells: []Cell, cols: u16, rows: u16, background: [4]u8, face: Face, atlas: *Atlas, now_ms: u64) u32 {
    const current = m.shown(now_ms);
    const dark = Frame.isDark(background);
    const set = if (dark) &pictures else &light_pictures;
    const picture = &set[@intFromEnum(current.pose)];
    const top = origin(cols, rows);
    var visible = false;
    for (picture, 0..) |line, y| {
        const row = top.row + @as(i32, @intCast(y));
        if (row < 0) continue;
        for (line, 0..) |dot, x| {
            const col = top.col + @as(i32, @intCast(x));
            if (dot.bits == 0 or col < 0 or col >= cols) continue;
            const cell = blank(cells, cols, @intCast(col), @intCast(row), background) orelse continue;
            cell.glyph = atlas.get(face, &braille(dot.bits));
            cell.fg = faint(dot.color, background, if (dark) strength else light_strength);
            visible = true;
        }
    }
    const next_ms = if (visible) current.next_ms else 0;
    const said_for = now_ms -| m.said_ms;
    // Only beside the picture, so the tail points at it.
    if (!visible or m.said_len == 0 or said_for >= bubble_ms or !m.drawBubble(cells, cols, rows, background, face, atlas)) return next_ms;
    const gone_ms: u32 = @intCast(bubble_ms - said_for);
    return if (next_ms == 0) gone_ms else @min(next_ms, gone_ms);
}

/// Draws what the mascot said in a bubble of dots left of the picture, its tail toward it, into blank cells.
/// Returns false when the bubble does not fit there (a narrow or short screen).
fn drawBubble(m: *const Mascot, cells: []Cell, cols: u16, rows: u16, background: [4]u8, face: Face, atlas: *Atlas) bool {
    const words = m.said[0..m.said_len];
    var span: i32 = 0;
    const view = std.unicode.Utf8View.init(words) catch return false;
    var it = view.iterator();
    while (it.nextCodepoint()) |c| span += cellWidth(c);
    const top = origin(cols, rows);
    const inner = span + 2 * bubble_pad;
    const left = top.col - bubble_gap - inner;
    const row = top.row + 1;
    if (left < 0 or row < 0 or row + bubble_rows >= rows) return false;

    // The dots, cell by cell from (left, row): the outline, rounded at the corners, and the tail.
    var bits: [bubble_rows + 1][said_max + 2 * bubble_pad + tail_cols]u8 = @splat(@splat(0));
    const x2 = inner * dots_across - 1;
    const y1 = outline_top;
    const y2 = bubble_rows * dots_down - outline_bottom;
    var x: i32 = 2;
    while (x <= x2 - 2) : (x += 1) {
        setDot(&bits, x, y1);
        if (x <= x2 - tail_from or x >= x2 - tail_to) setDot(&bits, x, y2);
    }
    var y: i32 = y1 + 2;
    while (y <= y2 - 2) : (y += 1) {
        setDot(&bits, 0, y);
        setDot(&bits, x2, y);
    }
    for ([_][2]i32{ .{ 1, y1 + 1 }, .{ x2 - 1, y1 + 1 }, .{ 1, y2 - 1 }, .{ x2 - 1, y2 - 1 } }) |corner| setDot(&bits, corner[0], corner[1]);
    for ([_]i32{ x2 - tail_from, x2 - tail_to }) |from| {
        const dx = x2 + tail_tip.x - from;
        const steps = @max(dx, tail_tip.y);
        var step: i32 = 1;
        while (step <= steps) : (step += 1) {
            setDot(&bits, from + @divFloor(dx * step * 2 + steps, steps * 2), y2 + @divFloor(tail_tip.y * step * 2 + steps, steps * 2));
        }
    }

    const dark = Frame.isDark(background);
    const color = if (dark) bubble_color else lifted(turned(bubble_color));
    for (bits, 0..) |line, dy| for (line, 0..) |dots, dx| {
        const at_col = left + @as(i32, @intCast(dx));
        if (dots == 0 or at_col >= cols) continue;
        const cell = blank(cells, cols, @intCast(at_col), @intCast(row + @as(i32, @intCast(dy))), background) orelse continue;
        cell.glyph = atlas.get(face, &braille(dots));
        cell.fg = faint(color, background, if (dark) strength else light_strength);
    };

    // The words on the middle row, a wide character over two cells, where both are blank.
    var col = left + bubble_pad;
    it = view.iterator();
    while (it.nextCodepointSlice()) |char| {
        const wide = cellWidth(std.unicode.utf8Decode(char) catch continue) == 2;
        defer col += if (wide) 2 else 1;
        const text_row: u16 = @intCast(row + 1);
        const cell = blank(cells, cols, @intCast(col), text_row, background) orelse continue;
        if (wide) {
            const tail = blank(cells, cols, @intCast(col + 1), text_row, background) orelse continue;
            tail.flags = Cell.Flags.wide_tail;
        }
        cell.glyph = atlas.get(face, char);
        cell.fg = faint(color, background, words_strength);
    }
    return true;
}

/// Sets the dot (x, y) of the bubble's cells: two dots per cell across, four down.
fn setDot(bits: anytype, x: i32, y: i32) void {
    const col: usize = @intCast(@divFloor(x, dots_across));
    const row: usize = @intCast(@divFloor(y, dots_down));
    const dx: u3 = @intCast(@mod(x, dots_across));
    const dy: u3 = @intCast(@mod(y, dots_down));
    // Braille dots 1 to 3 go down the left, 4 to 6 down the right, and 7 and 8 are the bottom pair.
    const upper = dots_down - 1;
    bits[row][col] |= @as(u8, 1) << if (dy < upper) dx * upper + dy else upper * dots_across + dx;
}

/// Cells a character takes. The bubble holds upaa's own words (Localizable.strings), so the East Asian wide ranges
/// they use are enough.
fn cellWidth(c: u21) i32 {
    const wide = (c >= 0x1100 and c <= 0x115F) or (c >= 0x2E80 and c <= 0xA4CF) or (c >= 0xAC00 and c <= 0xD7A3) or
        (c >= 0xF900 and c <= 0xFAFF) or (c >= 0xFE30 and c <= 0xFE4F) or (c >= 0xFF00 and c <= 0xFF60) or
        (c >= 0xFFE0 and c <= 0xFFE6);
    return if (wide) 2 else 1;
}

fn origin(cols: u16, rows: u16) struct { col: i32, row: i32 } {
    return .{ .col = @as(i32, cols) - width - right_margin, .row = @as(i32, rows) - height };
}

const Shown = struct { pose: Pose, next_ms: u32 };

fn shown(m: Mascot, now_ms: u64) Shown {
    const t = now_ms -| m.greeted_ms;
    if (t < total(&greeting)) return at(&greeting, t);
    const idle_t = t - total(&greeting);
    // Whole loops, counted from the end of the greeting, until rest_after_ms past the last wake.
    const awake_ms = (m.woke_ms + rest_after_ms) -| (m.greeted_ms + total(&greeting));
    const loops = (awake_ms + total(&idle) - 1) / total(&idle);
    if (idle_t >= loops * total(&idle)) return .{ .pose = .closed, .next_ms = 0 };
    return at(&idle, idle_t % total(&idle));
}

fn at(steps: []const Step, t: u64) Shown {
    var left = t;
    for (steps) |step| {
        if (left < step.ms) return .{ .pose = step.pose, .next_ms = @intCast(step.ms - left) };
        left -= step.ms;
    }
    unreachable;
}

fn total(steps: []const Step) u64 {
    var sum: u64 = 0;
    for (steps) |step| sum += step.ms;
    return sum;
}

/// The cell at (col, row) if nothing is drawn in it: no glyph, no flags (underline, half of a wide character),
/// and the default background.
fn blank(cells: []Cell, cols: u16, col: u16, row: u16, background: [4]u8) ?*Cell {
    const cell = &cells[@as(usize, row) * cols + col];
    if (cell.glyph.width != 0 or cell.flags != 0 or !std.mem.eql(u8, &cell.bg, &background)) return null;
    return cell;
}

fn braille(bits: u8) [3]u8 {
    return .{ 0xE2, 0xA0 | (bits >> 6), 0x80 | (bits & 0x3F) };
}

/// The color with show parts (out of parts) of it over the background.
fn faint(color: [3]u8, background: [4]u8, show: i32) [4]u8 {
    var out = background;
    for (color, out[0..3]) |c, *o| {
        const bg: i32 = o.*;
        o.* = @intCast(bg + @divTrunc((@as(i32, c) - bg) * show, parts));
    }
    return out;
}

/// Reads one picture: lines of braille characters and spaces, colored with \x1b[38;2;r;g;bm and reset with \x1b[0m.
fn parse(comptime ans: []const u8) Picture {
    var picture: Picture = @splat(@splat(.{}));
    var row: usize = 0;
    var col: usize = 0;
    var color: [3]u8 = .{ 0, 0, 0 };
    var i: usize = 0;
    while (i < ans.len) {
        switch (ans[i]) {
            '\n' => {
                row += 1;
                col = 0;
                i += 1;
            },
            ' ' => {
                col += 1;
                i += 1;
            },
            0x1B => {
                const end = std.mem.indexOfScalarPos(u8, ans, i, 'm').?;
                var params = std.mem.splitScalar(u8, ans[i + 2 .. end], ';');
                if (std.mem.eql(u8, params.first(), "38")) {
                    _ = params.next();
                    for (&color) |*channel| channel.* = std.fmt.parseInt(u8, params.next().?, 10) catch unreachable;
                }
                i = end + 1;
            },
            // U+2800 to U+28FF is E2 A0..A3 80..BF in UTF-8.
            0xE2 => {
                picture[row][col] = .{ .bits = (ans[i + 1] & 0x03) << 6 | (ans[i + 2] & 0x3F), .color = color };
                col += 1;
                i += 3;
            },
            else => @compileError("unexpected byte in the mascot picture"),
        }
    }
    if (row != height) @compileError("the mascot picture must have 18 lines");
    return picture;
}

test "the pictures differ by pose" {
    for (pictures) |picture| {
        var dots: usize = 0;
        for (picture) |line| for (line) |dot| {
            if (dot.bits != 0) dots += 1;
        };
        try std.testing.expect(dots > 200);
    }
    const closed = pictures[@intFromEnum(Pose.closed)];
    for ([_]Pose{ .wide, .blink, .gill_a }) |pose| {
        try std.testing.expect(!std.meta.eql(closed, pictures[@intFromEnum(pose)]));
    }
}

test "turning a color's lightness over keeps its hue, and turning it again gives it back" {
    const lavender = [3]u8{ 196, 190, 222 };
    try std.testing.expectEqual([3]u8{ 39, 33, 65 }, turned(lavender));
    try std.testing.expectEqual(lavender, turned(turned(lavender)));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, turned(.{ 0, 0, 0 }));
}

test "greets, then idles, and greets again when poked" {
    var m: Mascot = .init(10_000);
    try std.testing.expectEqual(Shown{ .pose = .closed, .next_ms = 600 }, m.shown(10_000));
    try std.testing.expectEqual(Shown{ .pose = .half, .next_ms = 10 }, m.shown(10_650));
    const idle_start = 10_000 + total(&greeting);
    try std.testing.expectEqual(Pose.gill_a, m.shown(idle_start).pose);
    try std.testing.expectEqual(Pose.gill_a, m.shown(idle_start + total(&idle)).pose);

    m.poke(20_000);
    try std.testing.expectEqual(Pose.half, m.shown(20_000).pose);
}

test "rests with the mouth closed at the end of a loop when nothing happens, and idles again when woken" {
    var m: Mascot = .init(0);
    const loop = total(&idle);
    const idle_start = total(&greeting);
    // The loop that is playing when rest_after_ms passes is played to its end.
    const rest_at = idle_start + (rest_after_ms - idle_start + loop - 1) / loop * loop;
    try std.testing.expect(m.shown(rest_at - 1).next_ms > 0);
    const rest: Shown = .{ .pose = .closed, .next_ms = 0 };
    try std.testing.expectEqual(rest, m.shown(rest_at));
    try std.testing.expectEqual(rest, m.shown(rest_at + 600_000));

    m.wake(rest_at + 600_000);
    try std.testing.expect(m.shown(rest_at + 600_000).next_ms > 0);
    try std.testing.expect(m.shown(rest_at + 600_000 + rest_after_ms - 1).next_ms > 0);
    try std.testing.expectEqual(rest, m.shown(rest_at + 600_000 + rest_after_ms + loop));
}

test "drawn only into blank cells, at the bottom right" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    const cols = 80;
    const rows = 24;
    const bg = [4]u8{ 0, 0, 0, 255 };
    var cells: [cols * rows]Cell = undefined;
    for (&cells, 0..) |*cell, i| cell.* = .{ .col = @intCast(i % cols), .row = @intCast(i / cols), .glyph = .{}, .fg = .{ 255, 255, 255, 255 }, .bg = bg };

    // A cell of the picture that has dots, with text already in it.
    const m: Mascot = .init(0);
    const picture = &pictures[@intFromEnum(m.shown(0).pose)];
    const top = origin(cols, rows);
    const y = 10;
    const x = for (picture[y], 0..) |dot, x| {
        if (dot.bits != 0) break x;
    } else unreachable;
    const text_index = @as(usize, @intCast(top.row + y)) * cols + @as(usize, @intCast(top.col)) + x;
    cells[text_index].glyph = atlas.get(face, "A");
    const text_cell = cells[text_index];

    try std.testing.expectEqual(@as(u32, 600), m.draw(&cells, cols, rows, bg, face, &atlas, 0));
    try std.testing.expectEqual(text_cell, cells[text_index]);
    const beside = cells[text_index + 1];
    if (picture[y][x + 1].bits != 0) {
        try std.testing.expect(beside.glyph.width > 0);
        try std.testing.expect(beside.fg[0] < picture[y][x + 1].color[0]);
    }

    try std.testing.expect(covers(cols, rows, top.col, rows - 1));
    try std.testing.expect(!covers(cols, rows, top.col - 1, rows - 1));
}

test "a light background gets the turned pictures, darker than it" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    const cols = 80;
    const rows = 24;
    const bg = [4]u8{ 255, 255, 255, 255 };
    var cells: [cols * rows]Cell = undefined;
    for (&cells, 0..) |*cell, i| cell.* = .{ .col = @intCast(i % cols), .row = @intCast(i / cols), .glyph = .{}, .fg = .{ 0, 0, 0, 255 }, .bg = bg };

    const m: Mascot = .init(0);
    _ = m.draw(&cells, cols, rows, bg, face, &atlas, 0);
    const top = origin(cols, rows);
    for (light_pictures[@intFromEnum(m.shown(0).pose)], 0..) |line, y| for (line, 0..) |dot, x| {
        if (dot.bits == 0) continue;
        const cell = cells[@as(usize, @intCast(top.row + @as(i32, @intCast(y)))) * cols + @as(usize, @intCast(top.col)) + x];
        try std.testing.expectEqual(atlas.get(face, &braille(dot.bits)), cell.glyph);
        try std.testing.expect(cell.fg[0] < bg[0]);
    };
}

test "says words in a bubble left of the picture for a while, and not where it does not fit (#262)" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    const bg = [4]u8{ 0, 0, 0, 255 };
    const cols = 106;
    const rows = 24;
    var cells: [cols * rows]Cell = undefined;
    const reset = struct {
        fn all(out: []Cell, across: u16, ground: [4]u8) void {
            for (out, 0..) |*cell, i| cell.* = .{ .col = @intCast(i % across), .row = @intCast(i / across), .glyph = .{}, .fg = .{ 255, 255, 255, 255 }, .bg = ground };
        }
    }.all;
    reset(&cells, cols, bg);

    var m: Mascot = .init(0);
    const said_at = 100_000;
    m.say("15時だよ", said_at);
    // Opens its mouth as in the greeting, and draws again when the greeting moves on.
    try std.testing.expectEqual(Pose.half, m.shown(said_at).pose);
    try std.testing.expect(m.draw(&cells, cols, rows, bg, face, &atlas, said_at) > 0);

    // The words sit on the bubble's middle row, ending bubble_pad + bubble_gap columns left of the picture, "時" over two cells.
    const top = origin(cols, rows);
    const text_row: usize = @intCast(top.row + 2);
    const end: usize = @intCast(top.col - bubble_gap - bubble_pad);
    const line = cells[text_row * cols ..][0..cols];
    try std.testing.expectEqual(atlas.get(face, "1"), line[end - 8].glyph);
    try std.testing.expectEqual(atlas.get(face, "時"), line[end - 6].glyph);
    try std.testing.expectEqual(Cell.Flags.wide_tail, line[end - 5].flags);
    try std.testing.expectEqual(atlas.get(face, "よ"), line[end - 2].glyph);
    // The bubble's side is dots, and the cells inside it beside the words stay blank.
    try std.testing.expect(line[end + bubble_pad - 1].glyph.width > 0);
    try std.testing.expectEqual(@as(u16, 0), line[end].glyph.width);

    // Gone after bubble_ms, when the picture rests.
    reset(&cells, cols, bg);
    const rest_ms = said_at + rest_after_ms + 60_000;
    try std.testing.expectEqual(@as(u32, 0), m.draw(&cells, cols, rows, bg, face, &atlas, rest_ms));
    try std.testing.expectEqual(@as(u16, 0), cells[text_row * cols + end - 8].glyph.width);

    // Too narrow for the bubble beside the picture: the picture alone.
    const narrow = width + right_margin + 4;
    var small: [narrow * rows]Cell = undefined;
    reset(&small, narrow, bg);
    m.say("15時だよ", said_at);
    try std.testing.expectEqual(@as(u32, 600), m.draw(&small, narrow, rows, bg, face, &atlas, said_at - 600));
}

test "words too long for the bubble are cut at a whole character" {
    var m: Mascot = .init(0);
    const count = said_max / 3 + 1;
    var words: [count * 3]u8 = undefined;
    for (0..count) |i| @memcpy(words[i * 3 ..][0..3], "あ");
    m.say(&words, 0);
    try std.testing.expectEqual(@as(usize, said_max / 3 * 3), m.said_len);
    try std.testing.expect(std.unicode.utf8ValidateSlice(m.said[0..m.said_len]));
}
