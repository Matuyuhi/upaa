//! Walks libghostty-vt's render state and builds the cell data.
const Frame = @This();

const std = @import("std");
const vt = @import("ghostty");
const Atlas = @import("../font/Atlas.zig");
const Face = @import("../font/Face.zig");
const Image = @import("../font/Image.zig");
const Cell = @import("Cell.zig").Cell;
const Preedit = @import("Preedit.zig").Preedit;
const SeenCells = @import("SeenCells.zig");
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
    /// The cell with the cursor, the left half when it is on a wide character. Meaningless when cursor_in_view is false.
    cursor_col: u16 = 0,
    cursor_row: u16 = 0,
    /// The cell is in view, also while the program hides the cursor, as Claude Code does with it at its input.
    cursor_in_view: bool = false,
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
/// preedit is the text being composed, overlaid from the cursor's cell on, also where the program hides the cursor.
/// matches are the find bar's matches in view (Session.updateRenderState), marked in yellow. link is the web address
/// under the pointer while Cmd is held, underlined. focused is whether typing goes to the pane (Cursor.Shape).
pub fn build(frame: *Frame, state: vt.GhosttyRenderState, face: Face, atlas: *Atlas, preedit: Preedit,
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

    const cursor = readCursor(state);
    const cursor_shown = cursor.visible and cursor.viewport_has_value;
    const look: Cursor = .{
        .color = if (colors.cursor_has_value) rgba(colors.cursor) else default_fg,
        .text = default_bg,
        .shape = Cursor.shapeOf(cursor.visual_style, focused),
    };
    info.cursor_color = look.color;
    if (cursorCell(cursor)) |cell| {
        info.cursor_in_view = true;
        info.cursor_col = cell.x;
        info.cursor_row = @intCast(cell.y);
    }

    if (vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, @ptrCast(&frame.row_iter)) != vt.GHOSTTY_SUCCESS)
        return info;

    var seen: SeenCells = .{};
    var n: usize = 0;
    var row: u16 = 0;
    while (vt.ghostty_render_state_row_iterator_next(frame.row_iter)) : (row += 1) {
        if (vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, @ptrCast(&frame.row_cells)) != vt.GHOSTTY_SUCCESS)
            continue;

        var selected = std.mem.zeroes(vt.GhosttyRenderStateRowSelection);
        selected.size = @sizeOf(vt.GhosttyRenderStateRowSelection);
        const has_selection = vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selected) == vt.GHOSTTY_SUCCESS;

        var raw = std.mem.zeroes(vt.GhosttyCellsView);
        if (vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_CELLS_RAW, @ptrCast(&raw)) != vt.GHOSTTY_SUCCESS)
            continue;
        for (raw.ptr[0..raw.len], 0..) |value, i| {
            if (n == out.len) break;
            const col: u16 = @intCast(i);
            var cell = seen.get(value, row) orelse read: {
                if (vt.ghostty_render_state_row_cells_select(frame.row_cells, col) != vt.GHOSTTY_SUCCESS) break;
                const cell = frame.readCell(face, atlas, default_fg, default_bg, &colors);
                seen.put(value, row, cell);
                break :read cell;
            };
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
        const start = @as(usize, info.cursor_row) * info.cols + info.cursor_col;
        // The cursor goes under the find bar's matches, the composing text, which has its own, over them.
        if (cursor_shown and preedit.len == 0) drawCursor(out[0..n], start, look);
        markMatches(out[0..n], info.cols, matches, default_bg);
        if (link) |span| for (cellsOf(out[0..n], info.cols, span)) |*cell| {
            cell.flags |= Cell.Flags.underline;
        };
        if (info.cursor_in_view and preedit.len > 0) overlayPreedit(out[0..n], info.cols, start, preedit, face, atlas, default_fg, default_bg, look);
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

/// Overlays the composing text from the cell start on (design #626, choice 2). While a clause is converted, it is
/// underlined thick and the rest dotted, without a cursor. Otherwise all of it has the plain underline, and the cursor.
fn overlayPreedit(cells: []Cell, cols: usize, start: usize, preedit: Preedit, face: Face, atlas: *Atlas, fg: [4]u8, bg: [4]u8, cursor: Cursor) void {
    const place = preedit.place(cols, cells.len / cols, start);
    moveUp(cells, cols, place.rows_up, fg, bg);
    var text = preedit.characters(cols, start - place.rows_up * cols);
    var end = text.cell;
    while (text.next()) |character| {
        if (character.cell + character.width > cells.len) break;
        // The last column, where a wide character had no room.
        clear(cells[end..character.cell], fg, bg);
        end = character.cell + character.width;
        const line = if (place.cursor != null) Cell.Flags.underline else Cell.Flags.converting |
            if (preedit.selects(character)) Cell.Flags.underline else Cell.Flags.underline_dotted;
        const taken = cells[character.cell..end];
        clear(taken, fg, bg);
        for (taken, 0..) |*cell, half| cell.flags = if (half == 0) line else line | Cell.Flags.wide_tail;
        taken[0].show(atlas.styled(face, .{}, character.utf8));
    }
    // The right half of a wide character whose left half the text covers.
    if (end < cells.len and cells[end].flags & Cell.Flags.wide_tail != 0) clear(cells[end..][0..1], fg, bg);
    if (place.cursor) |cell| drawCursor(cells, cell, cursor);
}

/// Moves the screen up by so many rows, which leaves as many empty ones at the bottom.
fn moveUp(cells: []Cell, cols: usize, rows: usize, fg: [4]u8, bg: [4]u8) void {
    if (rows == 0) return;
    const kept = cells.len - rows * cols;
    std.mem.copyForwards(Cell, cells[0..kept], cells[rows * cols ..]);
    for (cells[0..kept]) |*cell| cell.row -= @intCast(rows);
    clear(cells[kept..], fg, bg);
}

fn clear(cells: []Cell, fg: [4]u8, bg: [4]u8) void {
    for (cells) |*cell| cell.* = .{ .col = cell.col, .row = cell.row, .glyph = .{}, .fg = fg, .bg = bg };
}

/// Draws the cursor at the cell at, over both halves of a wide character: a block in the cells' colors, the other shapes
/// as edges the shader draws over the cells. Nothing past the last cell.
fn drawCursor(all: []Cell, at: usize, cursor: Cursor) void {
    if (at >= all.len) return;
    const wide = at + 1 < all.len and all[at + 1].flags & Cell.Flags.wide_tail != 0;
    const cells = all[at..][0..if (wide) 2 else 1];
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
pub const blink_interval_ms = 600;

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

fn readCell(frame: *Frame, face: Face, atlas: *Atlas, default_fg: [4]u8, default_bg: [4]u8, colors: *const vt.GhosttyRenderStateColors) Cell {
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
    var is_hidden = false;
    var underline_color: [4]u8 = @splat(0);
    if (frame.cellStyle()) |style| {
        if (style.flags & vt.GHOSTTY_STYLE_FLAG_INVERSE != 0) std.mem.swap([4]u8, &fg, &bg);
        is_hidden = style.flags & vt.GHOSTTY_STYLE_FLAG_INVISIBLE != 0;
        if (is_hidden) fg = bg else underline_color = chosen(style.underline_color, colors);
        look = .{ .bold = style.flags & vt.GHOSTTY_STYLE_FLAG_BOLD != 0, .italic = style.flags & vt.GHOSTTY_STYLE_FLAG_ITALIC != 0 };
        flags |= underlines[(style.flags >> vt.GHOSTTY_STYLE_UNDERLINE_SHIFT) & (underlines.len - 1)];
        for (marks) |mark| {
            if (style.flags & mark[0] != 0) flags |= mark[1];
        }
        if (flags & Cell.Flags.blink != 0) frame.blinking = true;
    }
    if (frame.cellWidth() == vt.GHOSTTY_CELL_WIDE_SPACER_TAIL) flags |= Cell.Flags.wide_tail;

    var buf: [max_cluster]u8 = undefined;
    const text = frame.cellText(&buf);
    var cell: Cell = .{ .col = 0, .row = 0, .glyph = .{}, .fg = fg, .bg = bg, .underline_color = underline_color, .flags = flags };
    const image: Image = if (text.len > 0) atlas.styled(face, look, text) else .{};
    // The background's color does not hide an image with its own.
    if (!(is_hidden and image.has_color)) cell.show(image);
    return cell;
}

/// The color a program chose, with an alpha of 0 when it chose none.
fn chosen(color: vt.GhosttyStyleColor, colors: *const vt.GhosttyRenderStateColors) [4]u8 {
    return switch (color.tag) {
        vt.GHOSTTY_STYLE_COLOR_PALETTE => rgba(colors.palette[color.value.palette]),
        vt.GHOSTTY_STYLE_COLOR_RGB => rgba(color.value.rgb),
        else => @splat(0),
    };
}

/// The style of the cell that row_cells is at, null for one with none.
pub inline fn cellStyle(frame: *const Frame) ?vt.GhosttyStyle {
    var has_styling = false;
    _ = vt.ghostty_render_state_row_cells_get(frame.row_cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &has_styling);
    if (!has_styling) return null;
    var style: vt.GhosttyStyle = undefined;
    const read = vt.ghostty_render_state_row_cells_get(frame.row_cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style);
    return if (read == vt.GHOSTTY_SUCCESS) style else null;
}

/// Whether the cell that row_cells is at has a wide character, or belongs to one.
pub inline fn cellWidth(frame: *const Frame) vt.GhosttyCellWide {
    var raw: vt.GhosttyCell = undefined;
    var wide: vt.GhosttyCellWide = vt.GHOSTTY_CELL_WIDE_NARROW;
    if (vt.ghostty_render_state_row_cells_get(frame.row_cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_cell_get(raw, vt.GHOSTTY_CELL_DATA_WIDE, &wide);
    return wide;
}

/// The longest grapheme cluster that is drawn, in bytes.
pub const max_cluster = 64;

/// The whole grapheme cluster in the cell that row_cells is at, so combining marks come with their base. Empty for one
/// longer than buf.
pub inline fn cellText(frame: *const Frame, buf: *[max_cluster]u8) []const u8 {
    var text: vt.GhosttyBuffer = .{ .ptr = buf, .cap = buf.len, .len = 0 };
    const read = vt.ghostty_render_state_row_cells_get(frame.row_cells, vt.GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &text);
    return if (read == vt.GHOSTTY_SUCCESS) buf[0..text.len] else "";
}

pub fn readCursor(state: vt.GhosttyRenderState) vt.GhosttyRenderStateCursor {
    var cursor = std.mem.zeroes(vt.GhosttyRenderStateCursor);
    cursor.size = @sizeOf(vt.GhosttyRenderStateCursor);
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor);
    return cursor;
}

/// The cursor's cell, null when it is not in view. On the right half of a wide character, the cursor covers the whole
/// character, from its left half.
pub fn cursorCell(cursor: vt.GhosttyRenderStateCursor) ?vt.GhosttyPointCoordinate {
    if (!cursor.viewport_has_value) return null;
    const x = if (cursor.wide_tail and cursor.viewport_x > 0) cursor.viewport_x - 1 else cursor.viewport_x;
    return .{ .x = x, .y = cursor.viewport_y };
}

fn rgba(color: vt.GhosttyColorRgb) [4]u8 {
    return .{ color.r, color.g, color.b, 255 };
}
