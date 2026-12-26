//! The cells of a frame already read, by libghostty-vt's value for them. Most of a screen is a few characters and blanks
//! over and over, and reading a cell through the library costs several calls.
const SeenCells = @This();

const vt = @import("ghostty");
const Cell = @import("Cell.zig").Cell;

/// A power of two (slot). More than the characters most screens show, and small enough for the stack.
const slots = 256;

entries: [slots]Entry = @splat(.{}),

const Entry = struct {
    value: vt.GhosttyCell = 0,
    /// Where the value stands for this cell; null while the entry is empty.
    rows: ?Rows = null,
    cell: Cell = undefined,
};

/// A value names its style by a number that another row can give another style, so a styled cell counts in its row only.
const Rows = union(enum) { every, one: u16 };

/// The cell read before for the value in the row, with the place it had then.
pub fn get(seen: *const SeenCells, value: vt.GhosttyCell, row: u16) ?Cell {
    const entry = &seen.entries[slot(value)];
    if (entry.value != value) return null;
    return switch (entry.rows orelse return null) {
        .every => entry.cell,
        .one => |only| if (only == row) entry.cell else null,
    };
}

/// Keeps the cell read for the value in the row, unless the value does not hold all of its text: of a character with
/// combining marks it has only the character.
pub fn put(seen: *SeenCells, value: vt.GhosttyCell, row: u16, cell: Cell) void {
    var content: vt.GhosttyCellContentTag = vt.GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME;
    _ = vt.ghostty_cell_get(value, vt.GHOSTTY_CELL_DATA_CONTENT_TAG, &content);
    if (content == vt.GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME) return;
    var styled = true;
    _ = vt.ghostty_cell_get(value, vt.GHOSTTY_CELL_DATA_HAS_STYLING, &styled);
    seen.entries[slot(value)] = .{ .value = value, .rows = if (styled) .{ .one = row } else .every, .cell = cell };
}

/// Spreads the values over the slots: characters next to each other differ in a few low bits only, wherever the library
/// keeps them in the value (Fibonacci hashing).
fn slot(value: vt.GhosttyCell) usize {
    const golden: u64 = 0x9E3779B97F4A7C15;
    return (value *% golden) >> (@bitSizeOf(u64) - @ctz(@as(u64, slots)));
}
