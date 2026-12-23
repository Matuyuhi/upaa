//! upaa's mascot (Mascot.zig): what it does when, and where it is drawn.
const std = @import("std");
const core = @import("core");
const Atlas = core.Atlas;
const Face = core.Face;
const Cell = core.Cell;
const Mascot = core.Mascot;
const width = Mascot.width;
const right_margin = Mascot.right_margin;
const said_max = Mascot.said_max;
const bubble_pad = Mascot.bubble_pad;
const bubble_gap = Mascot.bubble_gap;
const Pose = Mascot.Pose;
const pictures = Mascot.pictures;
const light_pictures = Mascot.light_pictures;
const turned = Mascot.turned;
const greeting = Mascot.greeting;
const idle = Mascot.idle;
const rest_after_ms = Mascot.rest_after_ms;
const covers = Mascot.covers;
const origin = Mascot.origin;
const Shown = Mascot.Shown;
const total = Mascot.total;
const braille = Mascot.braille;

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
