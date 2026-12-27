const vt = @import("ghostty");

/// A mouse event, for selecting text or for reporting to the program. Same layout as UpaaPointer in Sources/CUpaaCore.
pub const Pointer = extern struct {
    kind: Kind,
    /// GhosttyMouseButton (1 left, 2 right, 3 middle, 4 to 7 wheel up, down, left, right, 8 back,
    /// 9 forward), or 0 for a drag with none held, which is the pointer moving. Only used for reporting.
    button: u8 = 0,
    /// KeyEvent.Mods values added together. Only used for reporting.
    mods: u8 = 0,
    /// Option held: select a rectangle instead of running text.
    rectangle: bool = false,
    /// Position in drawable pixels from the top-left of the view.
    x: f64,
    y: f64,
    /// Monotonic event time, and the longest gap and distance between clicks that still count as a double or triple click.
    time_ns: u64 = 0,
    repeat_interval_ns: u64 = 0,
    repeat_distance: f64 = 0,
    cols: u32,
    rows: u32,
    cell_width: u32,
    cell_height: u32,
    padding_left: u32 = 0,
    padding_top: u32 = 0,
    padding_right: u32 = 0,
    padding_bottom: u32 = 0,
    /// Size of the whole view in pixels. Dragging past the top or bottom asks for autoscroll.
    screen_width: u32 = 0,
    screen_height: u32,

    pub const Kind = enum(u8) { press = 0, drag = 1, release = 2, autoscroll = 3, extend = 4 };

    /// The cell under the pointer, clamped to the grid.
    pub fn cell(p: Pointer) vt.GhosttyPointCoordinate {
        return .{ .x = @intCast(cellIndex(p.x, p.padding_left, p.cell_width, p.cols)), .y = cellIndex(p.y, p.padding_top, p.cell_height, p.rows) };
    }

    /// The edge between columns nearest to the pointer, 0 for the left one of the first.
    pub fn edge(p: Pointer) u32 {
        return cellIndex(p.x + @as(f64, @floatFromInt(p.cell_width)) / 2, p.padding_left, p.cell_width, p.cols + 1);
    }

    fn cellIndex(px: f64, padding: u32, size: u32, count: u32) u32 {
        const offset = px - @as(f64, @floatFromInt(padding));
        if (offset <= 0 or size == 0 or count == 0) return 0;
        return @min(@as(u32, @intFromFloat(offset / @as(f64, @floatFromInt(size)))), count - 1);
    }
};
