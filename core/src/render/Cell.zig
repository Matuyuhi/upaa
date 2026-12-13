//! One cell's data passed to Metal. Same layout as Cell in Shaders/terminal.metal (28 bytes).
const Atlas = @import("../font/Atlas.zig");

pub const Cell = extern struct {
    col: u16,
    row: u16,
    glyph: Atlas.Glyph,
    fg: [4]u8,
    bg: [4]u8,
    /// The sum of the Flags values.
    flags: u32 = 0,

    pub const Flags = struct {
        /// Draws an underline in the foreground color below the cell.
        pub const underline: u32 = 1 << 0;
        /// The right half of a wide character. The shader ignores it; the cursor covers it with the left half,
        /// and it tells the mascot the cell is taken.
        pub const wide_tail: u32 = 1 << 1;
        /// The edges of the cell that a cursor other than a filled block draws, in the cursor's color (Frame.Info's
        /// cursor_color): the left one for a bar, the bottom one for an underline, all around a hollow box.
        pub const cursor_left: u32 = 1 << 2;
        pub const cursor_top: u32 = 1 << 3;
        pub const cursor_right: u32 = 1 << 4;
        pub const cursor_bottom: u32 = 1 << 5;
    };

    comptime {
        if (@sizeOf(Cell) != 28) @compileError("Cell must be 28 bytes. Keep in sync with Shaders/terminal.metal");
    }
};
