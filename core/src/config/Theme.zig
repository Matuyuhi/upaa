//! Design A3's colors for light and dark mode, for what the file does not name.
const Theme = @This();

const vt = @import("ghostty");

foreground: vt.GhosttyColorRgb,
background: vt.GhosttyColorRgb,
/// Palette 2 to 5: green, yellow, blue, magenta. The others keep libghostty-vt's defaults.
palette: [4]vt.GhosttyColorRgb,

pub const light: Theme = .{
    .foreground = hex(0x1d1d1f),
    .background = hex(0xffffff),
    .palette = .{ hex(0x1a7f1a), hex(0x8a6a00), hex(0x0a49c9), hex(0x9b2393) },
};
pub const dark: Theme = .{
    .foreground = hex(0xf2f2f7),
    .background = hex(0x18181c),
    .palette = .{ hex(0x7ccf7c), hex(0xe5c07b), hex(0x6aa8ff), hex(0xd79be0) },
};

fn hex(value: u24) vt.GhosttyColorRgb {
    return .{ .r = @truncate(value >> 16), .g = @truncate(value >> 8), .b = @truncate(value) };
}
