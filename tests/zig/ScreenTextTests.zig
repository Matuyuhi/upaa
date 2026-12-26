//! What a pane shows as text, for VoiceOver (ScreenText.zig).
const std = @import("std");
const core = @import("core");
const vt = @import("ghostty");
const Frame = core.Frame;
const ScreenText = core.ScreenText;
const testing = std.testing;

/// A small terminal, and the text read of it.
const Screen = struct {
    terminal: vt.GhosttyTerminal,
    state: vt.GhosttyRenderState,
    frame: Frame,
    info: ScreenText = .{},
    units: [64]u16 = undefined,
    starts: [64]u32 = undefined,
    utf8: [128]u8 = undefined,

    fn init(cols: u16, rows: u16) !Screen {
        var terminal: vt.GhosttyTerminal = null;
        try testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, cols, rows));
        errdefer vt.ghostty_terminal_free(terminal);
        var state: vt.GhosttyRenderState = null;
        try testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
        errdefer vt.ghostty_render_state_free(state);
        return .{ .terminal = terminal, .state = state, .frame = try Frame.init() };
    }

    fn deinit(screen: *Screen) void {
        screen.frame.deinit();
        vt.ghostty_render_state_free(screen.state);
        vt.ghostty_terminal_free(screen.terminal);
    }

    /// The text once the program has written output.
    fn read(screen: *Screen, output: []const u8) ![]const u8 {
        vt.ghostty_terminal_vt_write(screen.terminal, output.ptr, output.len);
        try testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_update(screen.state, screen.terminal));
        screen.info = .read(&screen.frame, screen.state, &screen.units, &screen.starts);
        return screen.utf8[0..try std.unicode.utf16LeToUtf8(&screen.utf8, screen.units[0..screen.info.len])];
    }

    /// Selects from one cell to another.
    fn select(screen: *Screen, from: vt.GhosttyPointCoordinate, to: vt.GhosttyPointCoordinate) !void {
        var selection = std.mem.zeroes(vt.GhosttySelection);
        for ([_]vt.GhosttyPointCoordinate{ from, to }, [_]*vt.GhosttyGridRef{ &selection.start, &selection.end }) |cell, ref| {
            const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
            try testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_grid_ref(screen.terminal, point, ref));
        }
        try testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_set(screen.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection));
    }
};

test "each line is on its own, a wrapped one whole, without what is empty at the ends" {
    var screen = try Screen.init(5, 6);
    defer screen.deinit();
    try testing.expectEqualStrings("a b\n\nabcde  xy", try screen.read("a b  \r\n\r\nabcde  xy \x1b[H"));
    try testing.expectEqual(4, screen.info.rows);
    // The rows of the wrapped line, and those below the text, which all are at its end.
    try testing.expectEqual(5, screen.starts[2 * 5]);
    try testing.expectEqual(10, screen.starts[3 * 5]);
    try testing.expectEqual(14, screen.starts[4 * 5]);
    try testing.expectEqual(14, screen.starts[6 * 5 - 1]);
}

test "a character has one place for all of its cells, and all of its parts" {
    var screen = try Screen.init(6, 2);
    defer screen.deinit();
    // A wide character, one with a combining mark, one that is two units in UTF-16, and one with no room in the row.
    try testing.expectEqualStrings("あe\u{301}😀い", try screen.read("あe\u{301}😀い\x1b[H"));
    try testing.expectEqualSlices(u32, &.{ 0, 0, 1, 3, 3, 3, 5, 5, 6, 6, 6, 6 }, screen.starts[0..12]);
}

test "the cursor is where typing goes, also after spaces, below the text and hidden, but not out of view" {
    var screen = try Screen.init(6, 3);
    defer screen.deinit();
    try testing.expectEqualStrings("$ ", try screen.read("$ "));
    try testing.expectEqual(2, screen.info.cursor);
    try testing.expectEqualStrings("$ ls\n", try screen.read("ls\r\n\x1b[?25l"));
    try testing.expectEqual(5, screen.info.cursor);
    try testing.expectEqual(2, screen.info.rows);
    try testing.expect(screen.info.has_cursor);

    _ = try screen.read("1\r\n2\r\n3");
    _ = vt.ghostty_terminal_scroll_viewport(screen.terminal, .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    try testing.expectEqualStrings("$ ls\n1\n2", try screen.read(""));
    try testing.expect(!screen.info.has_cursor);
}

test "hidden text is not read" {
    var screen = try Screen.init(12, 1);
    defer screen.deinit();
    try testing.expectEqualStrings("key:       .", try screen.read("key: \x1b[8msecret\x1b[0m."));
}

test "what is selected is known by its first and last cells" {
    var screen = try Screen.init(6, 3);
    defer screen.deinit();
    try testing.expectEqualStrings("one\nあい\nend", try screen.read("one\r\nあい\r\nend"));
    try testing.expectEqual(screen.info.selected_start, screen.info.selected_end);
    const Case = struct { from: vt.GhosttyPointCoordinate, to: vt.GhosttyPointCoordinate, start: u32, end: u32 };
    for ([_]Case{
        // Up to a wide character, to the empty end of a row, and in the last row.
        .{ .from = .{ .x = 1, .y = 0 }, .to = .{ .x = 0, .y = 1 }, .start = 1, .end = 5 },
        .{ .from = .{ .x = 2, .y = 1 }, .to = .{ .x = 5, .y = 1 }, .start = 5, .end = 6 },
        .{ .from = .{ .x = 0, .y = 2 }, .to = .{ .x = 2, .y = 2 }, .start = 7, .end = 10 },
    }) |case| {
        try screen.select(case.from, case.to);
        _ = try screen.read("");
        try testing.expectEqual(case.start, screen.info.selected_start);
        try testing.expectEqual(case.end, screen.info.selected_end);
    }
}

test "a character without room is left out, and so is a row without room for its cells" {
    var screen = try Screen.init(4, 3);
    defer screen.deinit();
    _ = try screen.read("a😀b\r\ncd");
    const info: ScreenText = .read(&screen.frame, screen.state, screen.units[0..2], screen.starts[0..7]);
    try testing.expectEqual(2, info.len);
    try testing.expectEqualSlices(u16, &.{ 'a', 'b' }, screen.units[0..2]);
    try testing.expectEqualSlices(u32, &.{ 0, 1, 1, 1 }, screen.starts[0..4]);
    try testing.expectEqual(1, info.rows);
}
