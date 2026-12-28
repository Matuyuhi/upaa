//! One cell's data passed to Metal. Same layout as Cell in Shaders/terminal.metal (32 bytes).
const Atlas = @import("../font/Atlas.zig");
const Image = @import("../font/Image.zig");

pub const Cell = extern struct {
    col: u16,
    row: u16,
    glyph: Atlas.Glyph,
    fg: [4]u8,
    bg: [4]u8,
    /// The color of the underlines (SGR 58). With an alpha of 0 they have the foreground color.
    underline_color: [4]u8 = @splat(0),
    /// The sum of the Flags values.
    flags: u32 = 0,

    pub const Flags = struct {
        /// Draws an underline in underline_color below the cell.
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
        /// The other underlines (SGR 4:2 to 4:5), and in the foreground color the line through the text (SGR 9) and the
        /// one above it (SGR 53) (#309).
        pub const underline_double: u32 = 1 << 6;
        pub const underline_curly: u32 = 1 << 7;
        pub const underline_dotted: u32 = 1 << 8;
        pub const underline_dashed: u32 = 1 << 9;
        pub const strikethrough: u32 = 1 << 10;
        pub const overline: u32 = 1 << 11;
        /// Draws the glyph and the cell's lines at half strength (SGR 2).
        pub const faint: u32 = 1 << 12;
        /// The text blinks (SGR 5). The shader ignores it; Frame.blink hides the glyph and the lines while they are off.
        pub const blink: u32 = 1 << 13;
        /// Text an input method converts (#626): the underline is thick under the clause being converted, and a dotted
        /// one, under the rest of the text, has larger dots.
        pub const converting: u32 = 1 << 14;
        /// The glyph has its own colors (Image.has_color), as an emoji does, instead of the foreground color (#697).
        pub const color: u32 = 1 << 15;
        /// Every line drawn with the text.
        pub const lines = underline | underline_double | underline_curly | underline_dotted | underline_dashed | strikethrough | overline;
    };

    /// Makes the image the cell's glyph.
    pub fn show(cell: *Cell, image: Image) void {
        cell.glyph = image.glyph;
        if (image.has_color) cell.flags |= Flags.color;
    }

    comptime {
        if (@sizeOf(Cell) != 32) @compileError("Cell must be 32 bytes. Keep in sync with Shaders/terminal.metal");
    }
};
