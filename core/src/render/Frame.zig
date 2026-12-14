//! Walks libghostty-vt's render state and builds the cell data.
const Frame = @This();

const std = @import("std");
const vt = @import("ghostty");
const Atlas = @import("../font/Atlas.zig");
const Face = @import("../font/Face.zig");
const Cell = @import("Cell.zig").Cell;
const Session = @import("../term/Session.zig");

row_iter: vt.GhosttyRenderStateRowIterator,
row_cells: vt.GhosttyRenderStateRowCells,
/// The last build wrote cells that blink (Cell.Flags.blink), which blink then hides half of the time.
blinking: bool = false,

pub const Info = extern struct {
    /// Number of cells written.
    cell_count: u32 = 0,
    cols: u16 = 0,
    rows: u16 = 0,
    background: [4]u8 = .{ 0, 0, 0, 255 },
    atlas_generation: u64 = 0,
    /// The cell with the cursor, the left half when it is on a wide character. Used as the position for the candidate window.
    /// Meaningless when cursor_visible is false.
    cursor_col: u16 = 0,
    cursor_row: u16 = 0,
    cursor_visible: bool = false,
    /// The find bar's search has more of the scrollback to go through: draw again soon.
    searching: bool = false,
    /// Milliseconds until the screen should be drawn again: the mascot changes, blinking text goes on or off, or a
    /// program has held the screen for as long as it may (Session.Update.hold_ms). 0 if nothing is waiting.
    next_ms: u32 = 0,
    /// The color of the cursor's edges (Cell.Flags.cursor_*): the one the program set (OSC 12), or the default foreground.
    cursor_color: [4]u8 = .{ 0, 0, 0, 255 },
    /// The rows there are to scroll through (the scrollback and the screen), the row at the top of the view, and the
    /// rows in view, for the scroller (Session.Update's scrollbar).
    scroll_total: u64 = 0,
    scroll_top: u64 = 0,
    scroll_visible: u64 = 0,
};

/// How the cursor is drawn (#313). It does not blink.
const Cursor = struct {
    /// The block, or the edges of the other shapes: the color the program set (OSC 12), or the default foreground.
    color: [4]u8,
    /// The character under a block: the default background.
    text: [4]u8,
    shape: Shape,

    /// The shape the program asked for (DECSCUSR), a block until it does. Where typing does not go to the pane it is
    /// a hollow box, whatever the program asked for, as in Ghostty and Terminal.
    const Shape = enum { block, bar, underline, hollow };

    fn shapeOf(style: vt.GhosttyCursorStyle, focused: bool) Shape {
        if (!focused or style == vt.GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW) return .hollow;
        if (style == vt.GHOSTTY_CURSOR_STYLE_BAR) return .bar;
        if (style == vt.GHOSTTY_CURSOR_STYLE_UNDERLINE) return .underline;
        return .block;
    }
};

pub fn init() error{OutOfMemory}!Frame {
    var row_iter: vt.GhosttyRenderStateRowIterator = null;
    if (vt.ghostty_render_state_row_iterator_new(null, &row_iter) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_render_state_row_iterator_free(row_iter);
    var row_cells: vt.GhosttyRenderStateRowCells = null;
    if (vt.ghostty_render_state_row_cells_new(null, &row_cells) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    return .{ .row_iter = row_iter, .row_cells = row_cells };
}

pub fn deinit(frame: Frame) void {
    vt.ghostty_render_state_row_cells_free(frame.row_cells);
    vt.ghostty_render_state_row_iterator_free(frame.row_iter);
}

/// state must already be updated (after ghostty_render_state_update, or after begin/end_update).
/// Writes all cells of the screen to out. If out is too small, writes as many as fit.
/// preedit is the IME composing string (UTF-8). If not empty, it is overlaid with an underline starting at the cursor position.
/// matches are the find bar's matches in view (Session.updateRenderState), marked in yellow. link is the web address
/// under the pointer while Cmd is held, underlined. focused is whether typing goes to the pane (Cursor.Shape).
pub fn build(frame: *Frame, state: vt.GhosttyRenderState, face: Face, atlas: *Atlas, preedit: []const u8,
    matches: []const Session.Match, link: ?Session.Match, focused: bool, out: []Cell) Info {
    var info: Info = .{};
    frame.blinking = false;
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_COLS, &info.cols);
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_ROWS, &info.rows);

    var colors: vt.GhosttyRenderStateColors = std.mem.zeroes(vt.GhosttyRenderStateColors);
    colors.size = @sizeOf(vt.GhosttyRenderStateColors);
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_COLORS, &colors);
    const default_fg = rgba(colors.foreground);
    const default_bg = rgba(colors.background);
    info.background = default_bg;

    var cursor: vt.GhosttyRenderStateCursor = std.mem.zeroes(vt.GhosttyRenderStateCursor);
    cursor.size = @sizeOf(vt.GhosttyRenderStateCursor);
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor);
    const cursor_shown = cursor.visible and cursor.viewport_has_value;
    const look: Cursor = .{
        .color = if (colors.cursor_has_value) rgba(colors.cursor) else default_fg,
        .text = default_bg,
        .shape = Cursor.shapeOf(cursor.visual_style, focused),
    };
    info.cursor_color = look.color;
    if (cursor_shown) {
        info.cursor_visible = true;
        // On the right half of a wide character, the cursor covers the whole character, from its left half.
        info.cursor_col = if (cursor.wide_tail and cursor.viewport_x > 0) cursor.viewport_x - 1 else cursor.viewport_x;
        info.cursor_row = cursor.viewport_y;
    }

    if (vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, @ptrCast(&frame.row_iter)) != vt.GHOSTTY_SUCCESS)
        return info;

    var n: usize = 0;
    var row: u16 = 0;
    while (vt.ghostty_render_state_row_iterator_next(frame.row_iter)) : (row += 1) {
        if (vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, @ptrCast(&frame.row_cells)) != vt.GHOSTTY_SUCCESS)
            continue;

        var selected = std.mem.zeroes(vt.GhosttyRenderStateRowSelection);
        selected.size = @sizeOf(vt.GhosttyRenderStateRowSelection);
        const has_selection = vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selected) == vt.GHOSTTY_SUCCESS;

        var col: u16 = 0;
        while (vt.ghostty_render_state_row_cells_next(frame.row_cells)) : (col += 1) {
            if (n == out.len) break;
            var cell = frame.readCell(face, atlas, default_fg, default_bg);
            cell.col = col;
            cell.row = row;
            // Selected cells are drawn with foreground and background swapped.
            if (has_selection and col >= selected.start_x and col <= selected.end_x) std.mem.swap([4]u8, &cell.fg, &cell.bg);
            out[n] = cell;
            n += 1;
        }
    }

    // A cell's row and column are determined only when all cells were written.
    const full = n == @as(usize, info.cols) * info.rows;
    if (full) {
        const line = if (cursor_shown) out[@as(usize, info.cursor_row) * info.cols ..][0..info.cols] else out[0..0];
        // The cursor goes under the find bar's matches, the composing string over them.
        // While composing, the cursor is drawn after the composing string instead.
        if (cursor_shown and preedit.len == 0) drawCursor(line, info.cursor_col, look);
        markMatches(out[0..n], info.cols, matches, default_bg);
        if (link) |span| for (cellsOf(out[0..n], info.cols, span)) |*cell| {
            cell.flags |= Cell.Flags.underline;
        };
        if (cursor_shown and preedit.len > 0) overlayPreedit(line, info.cursor_col, preedit, face, atlas, default_fg, default_bg, look);
    }

    info.cell_count = @intCast(n);
    info.atlas_generation = atlas.generation;
    return info;
}

/// Design M5: the selected match in solid yellow with black text, the others tinted yellow, less over a dark background.
/// The cells are in rows, so a match that wraps onto the next row is one run of cells.
fn markMatches(cells: []Cell, cols: u16, matches: []const Session.Match, background: [4]u8) void {
    const yellow: [4]u8 = .{ 0xff, 0xd6, 0x0a, 0xff };
    const dark = isDark(background);
    // How much of the yellow the other matches take, in percent.
    const percent: u16 = if (dark) 35 else 45;
    for (matches) |match| {
        for (cellsOf(cells, cols, match)) |*cell| {
            if (match.selected) {
                cell.bg = yellow;
                cell.fg = .{ 0, 0, 0, 0xff };
            } else for (0..3) |i| {
                cell.bg[i] = @intCast((@as(u16, cell.bg[i]) * (100 - percent) + @as(u16, yellow[i]) * percent) / 100);
            }
        }
    }
}

/// The cells from a match's first to its last, none if it is not on the screen.
fn cellsOf(cells: []Cell, cols: u16, match: Session.Match) []Cell {
    const first = @as(usize, match.start.y) * cols + match.start.x;
    const last = @as(usize, match.end.y) * cols + match.end.x;
    return if (first <= last and last < cells.len) cells[first .. last + 1] else cells[0..0];
}

/// Whether a background is dark: below the middle (128) on average over the three channels.
pub fn isDark(background: [4]u8) bool {
    return @as(u32, background[0]) + background[1] + background[2] < 3 * 128;
}

/// Overlays the composing string on the line from column start, with an underline. Clipped at the end of the line (no wrapping).
fn overlayPreedit(line: []Cell, start: u16, preedit: []const u8, face: Face, atlas: *Atlas, fg: [4]u8, bg: [4]u8, cursor: Cursor) void {
    const view = std.unicode.Utf8View.init(preedit) catch return;
    var it = view.iterator();
    var col: usize = start;
    while (it.nextCodepoint()) |codepoint| {
        const width: usize = vt.ghostty_unicode_codepoint_width(codepoint);
        // Zero-width combining characters cannot be drawn yet, so skip them.
        if (width == 0) continue;
        if (col + width > line.len) break;
        var utf8: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(codepoint, &utf8) catch continue;
        line[col].glyph = atlas.get(face, utf8[0..n]);
        for (line[col..][0..width], 0..) |*cell, i| {
            if (i > 0) cell.glyph = .{};
            cell.fg = fg;
            cell.bg = bg;
            cell.flags = Cell.Flags.underline;
        }
        col += width;
    }
    // The cursor sits right after the composing string.
    drawCursor(line, col, cursor);
}

/// Draws the cursor at column col of the line, over both halves of a wide character: a block in the cells' colors, the
/// other shapes as edges the shader draws over the cells.
fn drawCursor(line: []Cell, col: usize, cursor: Cursor) void {
    if (col >= line.len) return;
    const wide = col + 1 < line.len and line[col + 1].flags & Cell.Flags.wide_tail != 0;
    const cells = line[col..][0..if (wide) 2 else 1];
    switch (cursor.shape) {
        .block => for (cells) |*cell| {
            cell.bg = cursor.color;
            cell.fg = cursor.text;
        },
        .bar => cells[0].flags |= Cell.Flags.cursor_left,
        .underline => for (cells) |*cell| {
            cell.flags |= Cell.Flags.cursor_bottom;
        },
        .hollow => {
            for (cells) |*cell| cell.flags |= Cell.Flags.cursor_top | Cell.Flags.cursor_bottom;
            cells[0].flags |= Cell.Flags.cursor_left;
            cells[cells.len - 1].flags |= Cell.Flags.cursor_right;
        },
    }
}

/// Text that blinks (SGR 5) shows for this long, then is hidden for as long (#309).
const blink_interval_ms = 600;

/// Hides the glyphs and lines of the cells that blink while they are off at now_ms (clock.nowMs), leaving their
/// backgrounds. Returns the milliseconds until they go on or off next.
pub fn blink(cells: []Cell, now_ms: u64) u32 {
    if (now_ms / blink_interval_ms % 2 == 1) for (cells) |*cell| {
        if (cell.flags & Cell.Flags.blink == 0) continue;
        cell.glyph = .{};
        cell.flags &= ~Cell.Flags.lines;
    };
    return @intCast(blink_interval_ms - now_ms % blink_interval_ms);
}

/// The cell's flag for each kind of underline, in the order of the library's GhosttySgrUnderline. The kinds the
/// library does not have, which three bits could still hold, draw nothing.
const underlines = [8]u32{
    0,
    Cell.Flags.underline,
    Cell.Flags.underline_double,
    Cell.Flags.underline_curly,
    Cell.Flags.underline_dotted,
    Cell.Flags.underline_dashed,
    0,
    0,
};

/// The library's style flag, and the cell's flag for it.
const marks = [_][2]u32{
    .{ vt.GHOSTTY_STYLE_FLAG_FAINT, Cell.Flags.faint },
    .{ vt.GHOSTTY_STYLE_FLAG_BLINK, Cell.Flags.blink },
    .{ vt.GHOSTTY_STYLE_FLAG_STRIKETHROUGH, Cell.Flags.strikethrough },
    .{ vt.GHOSTTY_STYLE_FLAG_OVERLINE, Cell.Flags.overline },
};

fn readCell(frame: *Frame, face: Face, atlas: *Atlas, default_fg: [4]u8, default_bg: [4]u8) Cell {
    const cells = frame.row_cells;

    var fg = default_fg;
    var bg = default_bg;
    var color: vt.GhosttyColorRgb = undefined;
    if (vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &color) == vt.GHOSTTY_SUCCESS)
        fg = rgba(color);
    if (vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &color) == vt.GHOSTTY_SUCCESS)
        bg = rgba(color);

    var flags: u32 = 0;
    var look: Face.Style = .{};
    var has_styling = false;
    _ = vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &has_styling);
    if (has_styling) {
        var style: vt.GhosttyStyle = undefined;
        if (vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style) == vt.GHOSTTY_SUCCESS) {
            if (style.flags & vt.GHOSTTY_STYLE_FLAG_INVERSE != 0) std.mem.swap([4]u8, &fg, &bg);
            if (style.flags & vt.GHOSTTY_STYLE_FLAG_INVISIBLE != 0) fg = bg;
            look = .{ .bold = style.flags & vt.GHOSTTY_STYLE_FLAG_BOLD != 0, .italic = style.flags & vt.GHOSTTY_STYLE_FLAG_ITALIC != 0 };
            flags |= underlines[(style.flags >> vt.GHOSTTY_STYLE_UNDERLINE_SHIFT) & (underlines.len - 1)];
            for (marks) |mark| {
                if (style.flags & mark[0] != 0) flags |= mark[1];
            }
            if (flags & Cell.Flags.blink != 0) frame.blinking = true;
        }
    }

    var raw: vt.GhosttyCell = undefined;
    var wide: vt.GhosttyCellWide = vt.GHOSTTY_CELL_WIDE_NARROW;
    if (vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_cell_get(raw, vt.GHOSTTY_CELL_DATA_WIDE, &wide);
    if (wide == vt.GHOSTTY_CELL_WIDE_SPACER_TAIL) flags |= Cell.Flags.wide_tail;

    // The whole grapheme cluster, so combining marks are drawn with their base. A cluster longer than the buffer is not drawn.
    var text: [64]u8 = undefined;
    var buf: vt.GhosttyBuffer = .{ .ptr = &text, .cap = text.len, .len = 0 };
    const read = vt.ghostty_render_state_row_cells_get(cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &buf);
    const glyph: Atlas.Glyph = if (read == vt.GHOSTTY_SUCCESS and buf.len > 0) atlas.styled(face, look, text[0..buf.len]) else .{};

    return .{ .col = 0, .row = 0, .glyph = glyph, .fg = fg, .bg = bg, .flags = flags };
}

fn rgba(color: vt.GhosttyColorRgb) [4]u8 {
    return .{ color.r, color.g, color.b, 255 };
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
    const info = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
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
    try std.testing.expect(info.cursor_visible);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_row);

    // The composing string overlays from the cursor position (row 2, column 2) with an underline, and the cursor moves after it.
    const composing = frame.build(state, face, &atlas, "かa", &.{}, null, true, &cells);
    try std.testing.expectEqual(@as(u32, 30), composing.cell_count);
    try std.testing.expect(cells[11].glyph.width > face.metrics.cell_width);
    try std.testing.expectEqual(Cell.Flags.underline, cells[11].flags);
    try std.testing.expectEqual(@as(u16, 0), cells[12].glyph.width);
    try std.testing.expectEqual(Cell.Flags.underline, cells[12].flags);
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
    _ = frame.build(state, face, &atlas, "", &matches, null, true, &cells);
    try std.testing.expect(!std.mem.eql(u8, &a.bg, &cells[0].bg));
    try std.testing.expectEqual(a.fg, cells[0].fg);
    try std.testing.expectEqual(cells[0].bg, cells[1].bg);
    try std.testing.expectEqual(a.bg, cells[6].bg);
    try std.testing.expectEqual([4]u8{ 0xff, 0xd6, 0x0a, 0xff }, cells[9].bg);
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0xff }, cells[10].fg);

    // The link under the pointer with Cmd held: underlined, also where it wraps onto the next row.
    _ = frame.build(state, face, &atlas, "", &.{}, .{ .start = .{ .x = 8, .y = 0 }, .end = .{ .x = 1, .y = 1 } }, true, &cells);
    try std.testing.expectEqual(@as(u32, 0), cells[7].flags & Cell.Flags.underline);
    for (cells[8..12]) |cell| try std.testing.expect(cell.flags & Cell.Flags.underline != 0);
    try std.testing.expectEqual(@as(u32, 0), cells[12].flags & Cell.Flags.underline);

    // Selected cells have foreground and background swapped.
    var selection = std.mem.zeroes(vt.GhosttySelection);
    _ = vt.ghostty_terminal_grid_ref(terminal, .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = 0, .y = 0 } } }, &selection.start);
    _ = vt.ghostty_terminal_grid_ref(terminal, .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = 1, .y = 0 } } }, &selection.end);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual(a.fg, cells[0].bg);
    try std.testing.expectEqual(a.bg, cells[0].fg);
    try std.testing.expectEqual(a.bg, cells[2].fg);
}

test "the cursor covers both halves of a wide character" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 6, 1));
    defer vt.ghostty_terminal_free(terminal);
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);

    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();
    var frame = try Frame.init();
    defer frame.deinit();
    var cells: [6]Cell = undefined;

    // "aあb", then the cursor back onto あ (columns 1 and 2), as an input line does on the left arrow key.
    const input = "aあb\x1b[3D";
    vt.ghostty_terminal_vt_write(terminal, input.ptr, input.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    var info = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    const fg = cells[0].fg;
    const bg = cells[0].bg;
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(bg, cells[1].fg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[3].bg);

    // A cursor put on the right half covers the whole character, and the candidate window starts at its left half.
    const tail = "\x1b[3G";
    vt.ghostty_terminal_vt_write(terminal, tail.ptr, tail.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    info = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual(@as(u16, 1), info.cursor_col);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[0].bg);

    // While composing at column 0, the cursor after the composing string lands on あ and covers it whole.
    const home = "\r";
    vt.ghostty_terminal_vt_write(terminal, home.ptr, home.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, "x", &.{}, null, true, &cells);
    try std.testing.expectEqual(Cell.Flags.underline, cells[0].flags);
    try std.testing.expectEqual(fg, cells[1].bg);
    try std.testing.expectEqual(fg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[3].bg);

    // On a narrow character, the cursor stays one cell wide.
    const narrow = "\x1b[4G";
    vt.ghostty_terminal_vt_write(terminal, narrow.ptr, narrow.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual(fg, cells[3].bg);
    try std.testing.expectEqual(bg, cells[2].bg);
    try std.testing.expectEqual(bg, cells[4].bg);
}

test "the cursor takes the shape and color the program asks for, and is hollow where typing does not go" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 4, 1));
    defer vt.ghostty_terminal_free(terminal);
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);

    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();
    var frame = try Frame.init();
    defer frame.deinit();
    var cells: [4]Cell = undefined;
    const flags = Cell.Flags;

    // A bar (DECSCUSR 6) on あ: the left edge of its left half in the default foreground, the cells' colors as they were.
    const bar = "あ\r\x1b[6 q";
    vt.ghostty_terminal_vt_write(terminal, bar.ptr, bar.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    var info = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    const fg = cells[2].fg;
    const bg = cells[2].bg;
    try std.testing.expectEqual(flags.cursor_left, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail, cells[1].flags);
    try std.testing.expectEqual(bg, cells[0].bg);
    try std.testing.expectEqual(fg, info.cursor_color);

    // An underline (DECSCUSR 4) under both halves.
    const underline = "\x1b[4 q";
    vt.ghostty_terminal_vt_write(terminal, underline.ptr, underline.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    _ = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual(flags.cursor_bottom, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail | flags.cursor_bottom, cells[1].flags);

    // Where typing does not go, a hollow box around the whole character, whatever the shape.
    _ = frame.build(state, face, &atlas, "", &.{}, null, false, &cells);
    try std.testing.expectEqual(flags.cursor_left | flags.cursor_top | flags.cursor_bottom, cells[0].flags);
    try std.testing.expectEqual(flags.wide_tail | flags.cursor_top | flags.cursor_bottom | flags.cursor_right, cells[1].flags);
    try std.testing.expectEqual(bg, cells[0].bg);

    // A block (DECSCUSR 2) in the color the program set (OSC 12), the character in the default background.
    const red = "\x1b[2 q\x1b]12;#ff0000\x07";
    vt.ghostty_terminal_vt_write(terminal, red.ptr, red.len);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    info = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual([4]u8{ 0xff, 0, 0, 0xff }, info.cursor_color);
    try std.testing.expectEqual(info.cursor_color, cells[0].bg);
    try std.testing.expectEqual(info.cursor_color, cells[1].bg);
    try std.testing.expectEqual(bg, cells[0].fg);
    try std.testing.expectEqual(flags.wide_tail, cells[1].flags);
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

    _ = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expectEqual(atlas.styled(face, .{ .bold = true }, "B"), cells[0].glyph);
    try std.testing.expect(!std.meta.eql(atlas.get(face, "B"), cells[0].glyph));
    try std.testing.expectEqual(atlas.styled(face, .{ .italic = true }, "I"), cells[1].glyph);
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
    _ = frame.build(state, face, &atlas, "", &.{}, null, true, &cells);
    try std.testing.expect(!frame.blinking);
}
