//! Which cells of a frame stand for others with the same value (SeenCells.zig).
const std = @import("std");
const core = @import("core");
const vt = @import("ghostty");
const Cell = core.Cell;
const SeenCells = core.SeenCells;

test "a plain cell counts in every row, a styled one in its own, and one with marks nowhere" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 4, 1));
    defer vt.ghostty_terminal_free(terminal);
    const input = "a\x1b[1ma\x1b[0ma\u{301}";
    vt.ghostty_terminal_vt_write(terminal, input.ptr, input.len);
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(state, terminal));
    var rows: vt.GhosttyRenderStateRowIterator = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_row_iterator_new(null, &rows));
    defer vt.ghostty_render_state_row_iterator_free(rows);
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, @ptrCast(&rows));
    try std.testing.expect(vt.ghostty_render_state_row_iterator_next(rows));
    var values: vt.GhosttyCellsView = undefined;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_row_get(rows, vt.GHOSTTY_RENDER_STATE_ROW_DATA_CELLS_RAW, @ptrCast(&values)));
    try std.testing.expectEqual(@as(usize, 4), values.len);
    const plain, const bold, const marked, const blank = values.ptr[0..4].*;

    var seen: SeenCells = .{};
    const row = 3;
    for ([_]vt.GhosttyCell{ plain, bold, marked, blank }, 0..) |value, col| {
        try std.testing.expectEqual(@as(?Cell, null), seen.get(value, row));
        seen.put(value, row, .{ .col = @intCast(col), .row = row, .glyph = .{}, .fg = @splat(0), .bg = @splat(0) });
    }
    for ([_]u16{ row, row + 1 }) |at| {
        try std.testing.expectEqual(@as(u16, 0), seen.get(plain, at).?.col);
        try std.testing.expectEqual(@as(u16, 3), seen.get(blank, at).?.col);
        try std.testing.expectEqual(@as(?Cell, null), seen.get(marked, at));
    }
    try std.testing.expectEqual(@as(u16, 1), seen.get(bold, row).?.col);
    try std.testing.expectEqual(@as(?Cell, null), seen.get(bold, row + 1));
}
