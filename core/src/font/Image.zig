//! A glyph in the atlas, and whether it has its own colors (Cell.Flags.color).
const Glyph = @import("Atlas.zig").Glyph;

glyph: Glyph = .{},
has_color: bool = false,
