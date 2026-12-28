//! The cells a frame is drawn from (Frame.zig).
const std = @import("std");
const core = @import("core");
const vt = @import("ghostty");
const Atlas = core.Atlas;
const Face = core.Face;
const Cell = core.Cell;
const Session = core.Session;
const Frame = core.Frame;
const Preedit = core.Preedit;
const blink_interval_ms = Frame.blink_interval_ms;
const blink = Frame.blink;

/// A small terminal, and what its cells are drawn as.
const Screen = struct {
    terminal: vt.GhosttyTerminal,
    state: vt.GhosttyRenderState,
    face: Face,
    atlas: Atlas,
    frame: Frame,
    cells: [16]Cell = undefined,

    fn init(cols: u16, rows: u16) !Screen {
        var terminal: vt.GhosttyTerminal = null;
        try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, cols, rows));
        errdefer vt.ghostty_terminal_free(terminal);
        var state: vt.GhosttyRenderState = null;
        try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
        errdefer vt.ghostty_render_state_free(state);
        const face = try Face.init("Menlo", 26);
        errdefer face.deinit();
        var atlas = try Atlas.init();
        errdefer atlas.deinit();
        return .{ .terminal = terminal, .state = state, .face = face, .atlas = atlas, .frame = try Frame.init() };
    }

    fn deinit(screen: *Screen) void {
        screen.frame.deinit();
        screen.atlas.deinit();
        screen.face.deinit();
        vt.ghostty_render_state_free(screen.state);
        vt.ghostty_terminal_free(screen.terminal);
    }

    fn write(screen: *Screen, output: []const u8) !void {
        vt.ghostty_terminal_vt_write(screen.terminal, output.ptr, output.len);
        try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(screen.state, screen.terminal));
    }

    fn build(screen: *Screen, preedit: Preedit, matches: []const Session.Match, focused: bool) Frame.Info {
        return screen.frame.build(screen.state, screen.face, &screen.atlas, preedit, matches, null, focused, &screen.cells);
    }
};

/// Text being typed with an input method, the insertion point after it.
fn typed(text: []const u8) Preedit {
    return .{ .text = text.ptr, .len = text.len, .selected_start = text.len };
}

test "cells carry glyphs, colors and the cursor" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 10, 3));
    defer vt.ghostty_terminal_free(terminal);
    const input = "A\x1b[31mB\x1b[0m\x1b[7mC\x1b[0mあ\r\n\x1b[4mU\x1b[0m";
    vt.ghostty_terminal_vt_write(terminal, input.ptr, input.len);

    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));

    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();
    var frame = try Frame.init();
    defer frame.deinit();

    var cells: [64]Cell = undefined;
    const info = frame.build(state, face, &atlas, .{}, &.{}, null, true, &cells);
    try std.testing.expectEqual(@as(u32, 30), info.cell_count);
    try std.testing.expectEqual(@as(u16, 10), info.cols);

    const a = cells[0];
    const b = cells[1];
    const inverse = cells[2];
    const kana = cells[3];
    const kana_tail = cells[4];
    const empty = cells[6];
    const underlined = cells[10];
    const cursor = cells[11];

    try std.testing.expect(a.glyph.width > 0);
    try std.testing.expect(!std.mem.eql(u8, &a.fg, &b.fg));
    try std.testing.expectEqual(a.fg, inverse.bg);
    try std.testing.expectEqual(a.bg, inverse.fg);
    try std.testing.expect(kana.glyph.width > face.metrics.cell_width);
    // Nothing is drawn in the right half of a full-width character's cell.
    try std.testing.expectEqual(@as(u16, 0), kana_tail.glyph.width);
    try std.testing.expectEqual(Cell.Flags.wide_tail, kana_tail.flags);
    try std.testing.expectEqual(@as(u32, 0), kana.flags);
    try std.testing.expectEqual(a.fg, cursor.bg);
    try std.testing.expectEqual(@as(u16, 0), empty.glyph.width);
    try std.testing.expectEqual(a.bg, empty.bg);
    try std.testing.expectEqual(@as(u16, 1), cells[10].row);
    try std.testing.expectEqual(@as(u32, 0), a.flags);
    try std.testing.expectEqual(Cell.Flags.underline, underlined.flags);
    try std.testing.expect(info.cursor_in_view);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_row);

    // Where it is stays known while the program hides it.
    const hide = "\x1b[?25l";
    vt.ghostty_terminal_vt_write(terminal, hide, hide.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    const hidden = frame.build(state, face, &atlas, .{}, &.{}, null, true, &cells);
    try std.testing.expect(hidden.cursor_in_view);
    try std.testing.expectEqual(@as(u16, 1), hidden.cursor_col);
    try std.testing.expectEqual(@as(u16, 1), hidden.cursor_row);
    try std.testing.expectEqual(empty.bg, cells[11].bg);
    const show = "\x1b[?25h";
    vt.ghostty_terminal_vt_write(terminal, show, show.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));

    // The composing string overlays from the cursor position (row 2, column 2) with an underline, and the cursor moves after it.
    const composing = frame.build(state, face, &atlas, typed("かa"), &.{}, null, true, &cells);
    try std.testing.expectEqual(@as(u32, 30), composing.cell_count);
    try std.testing.expect(cells[11].glyph.width > face.metrics.cell_width);
    try std.testing.expectEqual(Cell.Flags.underline, cells[11].flags);
    try std.testing.expectEqual(@as(u16, 0), cells[12].glyph.width);
    try std.testing.expectEqual(Cell.Flags.underline | Cell.Flags.wide_tail, cells[12].flags);
    try std.testing.expect(cells[13].glyph.width > 0);
    try std.testing.expectEqual(a.fg, cells[14].bg);
    try std.testing.expectEqual(@as(u32, 0), cells[14].flags);
    // The original cursor position is overwritten by the composing string (no block remains).
    try std.testing.expectEqual(a.bg, cells[11].bg);

    // The find bar's matches: tinted, and the selected one yellow with black text, also where it wraps onto the next row.
    const matches = [_]Session.Match{
        .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 1, .y = 0 } },
        .{ .start = .{ .x = 9, .y = 0 }, .end = .{ .x = 0, .y = 1 }, .selected = true },
    };
    _ = frame.build(state, face, &atlas, .{}, &matches, null, true, &cells);
    try std.testing.expect(!std.mem.eql(u8, &a.bg, &cells[0].bg));
    try std.testing.expectEqual(a.fg, cells[0].fg);
    try std.testing.expectEqual(cells[0].bg, cells[1].bg);
    try std.testing.expectEqual(a.bg, cells[6].bg);
    try std.testing.expectEqual([4]u8{ 0xff, 0xd6, 0x0a, 0xff }, cells[9].bg);
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0xff }, cells[10].fg);

    // The link under the pointer with Cmd held: underlined, also where it wraps onto the next row.
    _ = frame.build(state, face, &atlas, .{}, &.{}, .{ .start = .{ .x = 8, .y = 0 }, .end = .{ .x = 1, .y = 1 } }, true, &cells);
    try std.testing.expectEqual(@as(u32, 0), cells[7].flags & Cell.Flags.underline);
    for (cells[8..12]) |cell| try std.testing.expect(cell.flags & Cell.Flags.underline != 0);
    try std.testing.expectEqual(@as(u32, 0), cells[12].flags & Cell.Flags.underline);

    // Selected cells have foreground and background swapped.
    var selection = std.mem.zeroes(vt.GhosttySelection);
    _ = vt.ghostty_terminal_grid_ref(terminal, .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = 0, .y = 0 } } }, &selection.start);
    _ = vt.ghostty_terminal_grid_ref(terminal, .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = 1, .y = 0 } } }, &selection.end);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, .{}, &.{}, null, true, &cells);
    try std.testing.expectEqual(a.fg, cells[0].bg);
    try std.testing.expectEqual(a.bg, cells[0].fg);
    try std.testing.expectEqual(a.bg, cells[2].fg);
}

test "the cursor covers both halves of a wide character" {
    var screen = try Screen.init(6, 1);
    defer screen.deinit();
    const cells = &screen.cells;

    // "aあb", then the cursor back onto あ (columns 1 and 2), as an input line does on the left arrow key.
    try screen.write("aあb\x1b[3D");
    var info = screen.build(.{}, &.{}, true);
    const fg = cells[0].fg;
    const bg = cells[0].bg;
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(bg, cells[1].fg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[3].bg);

    // A cursor put on the right half covers the whole character, and the candidate window starts at its left half.
    try screen.write("\x1b[3G");
    info = screen.build(.{}, &.{}, true);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[0].bg);

    // While composing at column 0, the cursor after the composing string lands on あ and covers it whole.
    try screen.write("\r");
    _ = screen.build(typed("x"), &.{}, true);
    try std.testing.expectEqual(Cell.Flags.underline, cells[0].flags);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[3].bg);

    // On a narrow character, the cursor stays one cell wide.
    try screen.write("\x1b[4G");
    _ = screen.build(.{}, &.{}, true);
    try std.testing.expectEqual(fg, cells[3].bg);
    try std.testing.expectEqual(bg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[4].bg);
}

test "the cursor takes the shape and color the program asks for, and is hollow where typing does not go" {
    var screen = try Screen.init(4, 1);
    defer screen.deinit();
    const cells = &screen.cells;
    const flags = Cell.Flags;

    // A bar (DECSCUSR 6) on あ: the left edge of its left half in the default foreground, the cells' colors as they were.
    try screen.write("あ\r\x1b[6 q");
    var info = screen.build(.{}, &.{}, true);
    const fg = cells[2].fg;
    const bg = cells[2].bg;
    try std.testing.expectEqual(flags.cursor_left, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail, cells[1].flags);
    try std.testing.expectEqual(bg, cells[0].bg);
    try std.testing.expectEqual(fg, info.cursor_color);

    // An underline (DECSCUSR 4) under both halves.
    try screen.write("\x1b[4 q");
    _ = screen.build(.{}, &.{}, true);
    try std.testing.expectEqual(flags.cursor_bottom, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail | flags.cursor_bottom, cells[1].flags);

    // Where typing does not go, a hollow box around the whole character, whatever the shape.
    _ = screen.build(.{}, &.{}, false);
    try std.testing.expectEqual(flags.cursor_left | flags.cursor_top | flags.cursor_bottom, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail | flags.cursor_top | flags.cursor_bottom | flags.cursor_right, cells[1].flags);
    try std.testing.expectEqual(bg, cells[0].bg);

    // A block (DECSCUSR 2) in the color the program set (OSC 12), the character in the default background.
    try screen.write("\x1b[2 q\x1b]12;#ff0000\x07");
    info = screen.build(.{}, &.{}, true);
    try std.testing.expectEqual([4]u8{ 0xff, 0, 0, 0xff }, info.cursor_color);
    try std.testing.expectEqual(info.cursor_color, cells[0].bg);
    try std.testing.expectEqual(info.cursor_color, cells[1].bg);
    try std.testing.expectEqual(bg, cells[0].fg);
    try std.testing.expectEqual(flags.wide_tail, cells[1].flags);
}

test "composing text goes on in the next row (#626)" {
    var screen = try Screen.init(4, 3);
    defer screen.deinit();
    const cells = &screen.cells;
    // The cursor is on d, in the last column, which has no room for a wide character.
    try screen.write("abcdefghijkl\x1b[1;4H");
    _ = screen.build(.{}, &.{}, true);
    const before = screen.cells;
    _ = screen.build(typed("あい"), &.{}, true);
    try std.testing.expectEqualSlices(Cell, before[0..3], cells[0..3]);
    try std.testing.expectEqual(@as(u16, 0), cells[3].glyph.width);
    try std.testing.expectEqual(before[0].bg, cells[3].bg);
    for (cells[4..8], 0..) |cell, i| {
        try std.testing.expectEqual(i % 2 == 0, cell.glyph.width > 0);
        try std.testing.expectEqual(Cell.Flags.underline, cell.flags & Cell.Flags.lines);
    }
    // The cursor goes on after it, over what is there.
    try std.testing.expectEqual(before[8].glyph, cells[8].glyph);
    try std.testing.expectEqual(before[8].fg, cells[8].bg);
    try std.testing.expectEqualSlices(Cell, before[9..12], cells[9..12]);
}

test "the screen moves up while composing text needs a row below its last (#626)" {
    var screen = try Screen.init(4, 3);
    defer screen.deinit();
    const cells = &screen.cells;
    try screen.write("abcdefghij");
    _ = screen.build(.{}, &.{}, true);
    const before = screen.cells;
    _ = screen.build(typed("xyz"), &.{}, true);
    // The second and third rows are the first and second now, with the text from the cursor's cell on.
    for (before[4..10], cells[0..6]) |old, cell| try std.testing.expectEqual(old.glyph, cell.glyph);
    for (cells[6..9]) |cell| try std.testing.expectEqual(Cell.Flags.underline, cell.flags);
    try std.testing.expectEqual(before[0].fg, cells[9].bg);
    for (cells[10..12]) |cell| try std.testing.expectEqual(@as(u16, 0), cell.glyph.width);
    for (cells[0..12], 0..) |cell, i| try std.testing.expectEqual([2]usize{ i % 4, i / 4 }, .{ cell.col, cell.row });
}

test "the clause being converted is underlined apart from the rest, with no cursor (#626)" {
    var screen = try Screen.init(8, 1);
    defer screen.deinit();
    const cells = &screen.cells;
    const flags = Cell.Flags;
    try screen.write("");
    _ = screen.build(.{ .text = "a漢字b", .len = "a漢字b".len, .selected_start = "a".len, .selected_len = "漢字".len }, &.{}, true);
    const clause = flags.converting | flags.underline;
    const rest = flags.converting | flags.underline_dotted;
    const expected = [_]u32{ rest, clause, clause | flags.wide_tail, clause, clause | flags.wide_tail, rest, 0, 0 };
    for (expected, cells[0..expected.len]) |flag, cell| {
        try std.testing.expectEqual(flag, cell.flags);
        try std.testing.expectEqual(cells[7].bg, cell.bg);
    }

    // Moved back into text that is typed, the insertion point has the cursor, on both halves of its character.
    _ = screen.build(.{ .text = "かな", .len = "かな".len, .selected_start = "か".len }, &.{}, true);
    for ([_]bool{ false, false, true, true, false }, cells[0..5]) |on, cell| {
        try std.testing.expectEqual(on, std.mem.eql(u8, &cell.bg, &cells[7].fg));
    }
}

test "the cursor before text composed over half of a wide character covers that text alone (#626)" {
    var screen = try Screen.init(4, 1);
    defer screen.deinit();
    const cells = &screen.cells;
    try screen.write("あb\r");
    _ = screen.build(.{ .text = "x", .len = 1 }, &.{}, true);
    try std.testing.expect(cells[0].glyph.width > 0);
    try std.testing.expectEqual(cells[2].fg, cells[0].bg);
    try std.testing.expectEqual(cells[2].bg, cells[1].bg);
}

test "a composing string shows where the program hides the cursor, as Claude Code does at its input (#626)" {
    var screen = try Screen.init(4, 1);
    defer screen.deinit();
    try screen.write("> \x1b[?25l");
    _ = screen.build(typed("a"), &.{}, true);
    try std.testing.expect(screen.cells[2].glyph.width > 0);
    try std.testing.expectEqual(Cell.Flags.underline, screen.cells[2].flags);
    // With the cursor after it, since the program's own is under the string.
    try std.testing.expectEqual(screen.cells[0].fg, screen.cells[3].bg);
}

test "a match that is not all on the screen marks nothing" {
    var screen = try Screen.init(4, 1);
    defer screen.deinit();
    try screen.write("abc\x1b[?25l");
    _ = screen.build(.{}, &.{}, true);
    const bg = screen.cells[0].bg;

    const matches = [_]Session.Match{
        .{ .start = .{ .x = 0, .y = 1 }, .end = .{ .x = 1, .y = 1 }, .selected = true },
        .{ .start = .{ .x = 3, .y = 0 }, .end = .{ .x = 0, .y = 1 } },
    };
    _ = screen.build(.{}, &matches, true);
    for (screen.cells[0..4]) |cell| try std.testing.expectEqual(bg, cell.bg);
}

test "bold and italic glyphs, faint text, the lines, and text that blinks" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 12, 1));
    defer vt.ghostty_terminal_free(terminal);
    const input = "\x1b[1mB\x1b[0;3mI\x1b[0;2mF\x1b[0;9mS\x1b[0;53mO\x1b[0;4:2mD\x1b[0;4:3mC\x1b[0;4:4mT\x1b[0;4:5mA\x1b[0;4;5mK\x1b[0mP";
    vt.ghostty_terminal_vt_write(terminal, input.ptr, input.len);
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));

    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();
    var frame = try Frame.init();
    defer frame.deinit();
    var cells: [12]Cell = undefined;
    const flags = Cell.Flags;

    _ = frame.build(state, face, &atlas, .{}, &.{}, null, true, &cells);
    try std.testing.expectEqual(atlas.styled(face, .{ .bold = true }, "B").glyph, cells[0].glyph);
    try std.testing.expect(!std.meta.eql(atlas.get(face, "B"), cells[0].glyph));
    try std.testing.expectEqual(atlas.styled(face, .{ .italic = true }, "I").glyph, cells[1].glyph);
    try std.testing.expectEqual(atlas.get(face, "F"), cells[2].glyph);
    const expected = [_]u32{ 0, 0, flags.faint, flags.strikethrough, flags.overline, flags.underline_double, flags.underline_curly, flags.underline_dotted, flags.underline_dashed, flags.underline | flags.blink, 0 };
    for (expected, cells[0..expected.len]) |flag, cell| try std.testing.expectEqual(flag, cell.flags);
    try std.testing.expect(frame.blinking);

    // On for one interval: nothing changes. Off for the next: the glyph and the underline go, the other cells stay.
    const shown = cells;
    try std.testing.expectEqual(@as(u32, blink_interval_ms), blink(&cells, 0));
    try std.testing.expectEqual(shown, cells);
    try std.testing.expectEqual(@as(u32, blink_interval_ms - 1), blink(&cells, blink_interval_ms + 1));
    try std.testing.expectEqual(@as(u16, 0), cells[9].glyph.width);
    try std.testing.expectEqual(flags.blink, cells[9].flags);
    try std.testing.expectEqual(shown[8], cells[8]);
    try std.testing.expectEqual(shown[10], cells[10]);

    // Without blinking text there is nothing to wait for.
    const plain = "\x1b[2J\x1b[HP";
    vt.ghostty_terminal_vt_write(terminal, plain.ptr, plain.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, .{}, &.{}, null, true, &cells);
    try std.testing.expect(!frame.blinking);
}

test "a cell has the color a program gave its underline, and an alpha of 0 where it gave none (#736)" {
    var screen = try Screen.init(8, 1);
    defer screen.deinit();
    // None yet, a color, the palette's red as the text has it, none again, and one of hidden text.
    try screen.write("\x1b[4ma\x1b[58;2;1;2;3mb\x1b[31;58;5;1mc\x1b[59md\x1b[58;5;1;8me\x1b[0m");
    _ = screen.build(.{}, &.{}, true);
    const none: [4]u8 = @splat(0);
    for ([_][4]u8{ none, .{ 1, 2, 3, 255 }, screen.cells[2].fg, none, none }, screen.cells[0..5]) |color, cell| try std.testing.expectEqual(color, cell.underline_color);
}

test "an emoji's cell says that it has its own colors, and one hidden by SGR 8 has no glyph (#697)" {
    var screen = try Screen.init(8, 1);
    defer screen.deinit();
    try screen.write("a✅\x1b[8m✅\x1b[0m✔✅");
    _ = screen.build(.{}, &.{}, true);
    const color = Cell.Flags.color;
    const tail = Cell.Flags.wide_tail;
    for ([_]u32{ 0, color, tail, 0, tail, 0, color, tail }, screen.cells[0..8]) |flags, cell| try std.testing.expectEqual(flags, cell.flags);
    try std.testing.expect(screen.cells[1].glyph.width > 0);
    try std.testing.expectEqual(@as(u16, 0), screen.cells[3].glyph.width);

    // Also while an input method composes it.
    try screen.write("\x1b[2J\x1b[H");
    _ = screen.build(typed("✅"), &.{}, true);
    try std.testing.expectEqual(color | Cell.Flags.underline, screen.cells[0].flags);
}

test "a character that comes again looks as it does there, not as it did before" {
    var screen = try Screen.init(8, 2);
    defer screen.deinit();
    const cells = &screen.cells;
    // The same letter plain, in a color, on a color and with two other marks, then on the next row plain and underlined.
    try screen.write("ee\x1b[31me\x1b[41me\x1b[0me\u{301}e\u{300}e\r\ne\x1b[4me\x1b[0m\x1b[?25l");
    _ = screen.build(.{}, &.{}, true);

    const plain = screen.atlas.get(screen.face, "e");
    for ([_]usize{ 0, 1, 2, 3, 6, 8, 9 }) |at| try std.testing.expectEqual(plain, cells[at].glyph);
    try std.testing.expectEqual(screen.atlas.get(screen.face, "e\u{301}"), cells[4].glyph);
    try std.testing.expectEqual(screen.atlas.get(screen.face, "e\u{300}"), cells[5].glyph);
    try std.testing.expect(!std.meta.eql(cells[4].glyph, cells[5].glyph));
    for ([_]usize{ 1, 4, 5, 6, 8, 9 }) |at| try std.testing.expectEqual(cells[0].fg, cells[at].fg);
    try std.testing.expect(!std.mem.eql(u8, &cells[0].fg, &cells[2].fg));
    try std.testing.expectEqual(cells[2].fg, cells[3].fg);
    try std.testing.expectEqual(cells[0].bg, cells[2].bg);
    try std.testing.expectEqual(cells[3].fg, cells[3].bg);
    try std.testing.expectEqual(@as(u32, 0), cells[8].flags);
    try std.testing.expectEqual(Cell.Flags.underline, cells[9].flags);
    // Each in its own place.
    for (cells, 0..) |cell, at| try std.testing.expectEqual([2]usize{ at % 8, at / 8 }, [2]usize{ cell.col, cell.row });
}
