//! What a pane shows as text, and where each cell's character is in it, for VoiceOver and other apps that read the
//! screen (#700).
const std = @import("std");
const vt = @import("ghostty");
const Frame = @import("Frame.zig");

/// Where the parts of the text are: in UTF-16 units from its start, as macOS counts.
pub const ScreenText = extern struct {
    len: u32 = 0,
    cols: u16 = 0,
    /// The rows up to the last with text, the cursor or a selected cell. Those below it are not in the text.
    rows: u16 = 0,
    /// Where the cursor's cell is, also while the program hides the cursor, and the selected cells in view, with their
    /// ends the same when none are. Meaningless when has_cursor is false: the cursor is not in view.
    cursor: u32 = 0,
    selected_start: u32 = 0,
    selected_end: u32 = 0,
    has_cursor: bool = false,

    /// state must already be updated, as for Frame.build. Writes the rows in view to out in UTF-16, a wrapped line as one,
    /// without the spaces that end a line, but for those before the cursor. Hidden text (SGR 8) is spaces, as it is not
    /// drawn. starts gets where the character of each cell begins, row by row, both halves of a wide one the same. A
    /// character that does not fit in out is left out, and so is a row that does not fit in starts.
    pub fn read(frame: *Frame, state: vt.GhosttyRenderState, out: []u16, starts: []u32) ScreenText {
        var self: ScreenText = .{};
        _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_COLS, &self.cols);
        const cols: usize = self.cols;
        const cursor = Frame.cursorCell(Frame.readCursor(state));
        self.has_cursor = cursor != null;
        if (vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, @ptrCast(&frame.row_iter)) != vt.GHOSTTY_SUCCESS)
            return self;

        var text: Writer = .{ .out = out };
        var in_selection = false;
        var row: u16 = 0;
        while (vt.ghostty_render_state_row_iterator_next(frame.row_iter)) : (row += 1) {
            const first = @as(usize, row) * cols;
            if (first + cols > starts.len) break;
            const cells = starts[first..][0..cols];
            @memset(cells, text.len);
            if (vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, @ptrCast(&frame.row_cells)) != vt.GHOSTTY_SUCCESS)
                continue;

            const row_start = text.len;
            const cursor_col: ?u16 = if (cursor) |cell| if (cell.y == row) cell.x else null else null;
            // Spaces that nothing has followed in the row yet.
            var spaces: u32 = 0;
            var col: u16 = 0;
            while (col < cols and vt.ghostty_render_state_row_cells_next(frame.row_cells)) : (col += 1) {
                // The cell belongs to the wide character before it, or was left empty by one that did not fit in the row.
                const wide = frame.cellWidth();
                if (wide == vt.GHOSTTY_CELL_WIDE_SPACER_TAIL or wide == vt.GHOSTTY_CELL_WIDE_SPACER_HEAD) {
                    cells[col] = if (col > 0) cells[col - 1] else text.len;
                    continue;
                }
                var buf: [Frame.max_cluster]u8 = undefined;
                const character = if (isHidden(frame)) "" else frame.cellText(&buf);
                const is_space = character.len == 0 or std.mem.eql(u8, character, " ");
                if (!is_space or cursor_col == col) {
                    text.addSpaces(spaces);
                    spaces = 0;
                }
                cells[col] = text.len + spaces;
                if (is_space) spaces += 1 else text.add(character);
            }
            const wraps = isWrapped(frame);
            if (wraps) text.addSpaces(spaces);
            // The row's last spaces, which were not written.
            for (cells) |*start| start.* = @min(start.*, text.len);

            if (cursor_col) |at| self.cursor = cells[at];
            var selected = std.mem.zeroes(vt.GhosttyRenderStateRowSelection);
            selected.size = @sizeOf(vt.GhosttyRenderStateRowSelection);
            const has_selection = vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selected) == vt.GHOSTTY_SUCCESS;
            if (has_selection and selected.end_x < cols) {
                if (!in_selection) self.selected_start = cells[selected.start_x];
                in_selection = true;
                self.selected_end = for (cells[selected.end_x..]) |start| {
                    if (start > cells[selected.end_x]) break start;
                } else text.len;
            }
            if (text.len > row_start or cursor_col != null or has_selection) {
                self.rows = row + 1;
                self.len = text.len;
            }
            if (!wraps) text.add("\n");
        }
        // The line ends of the empty rows at the bottom go.
        for (starts[0 .. @as(usize, row) * cols]) |*start| start.* = @min(start.*, self.len);
        return self;
    }
};

/// Writes text to out as UTF-16.
const Writer = struct {
    out: []u16,
    len: u32 = 0,

    fn add(self: *Writer, text: []const u8) void {
        const room = self.out[self.len..];
        const len = std.unicode.calcUtf16LeLen(text) catch return;
        if (len > room.len) return;
        self.len += @intCast(std.unicode.utf8ToUtf16Le(room, text) catch return);
    }

    fn addSpaces(self: *Writer, count: u32) void {
        for (0..count) |_| self.add(" ");
    }
};

/// Whether the program hides the text of the cell that the frame's iterator is at.
fn isHidden(frame: *Frame) bool {
    const style = frame.cellStyle() orelse return false;
    return style.flags & vt.GHOSTTY_STYLE_FLAG_INVISIBLE != 0;
}

/// Whether the line of the row that the frame's iterator is at goes on in the next one.
fn isWrapped(frame: *Frame) bool {
    var raw: vt.GhosttyRow = undefined;
    if (vt.ghostty_render_state_row_get(frame.row_iter, vt.GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw) != vt.GHOSTTY_SUCCESS) return false;
    var wraps = false;
    _ = vt.ghostty_row_get(raw, vt.GHOSTTY_ROW_DATA_WRAP, &wraps);
    return wraps;
}
