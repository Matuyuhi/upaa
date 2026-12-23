//! The fonts (Face.zig): the cell's size, the fallback fonts, and each style's font.
const std = @import("std");
const core = @import("core");
const c = @import("apple");
const Face = core.Face;
const Style = Face.Style;
const bold_trait = Face.bold_trait;
const italic_trait = Face.italic_trait;

test "Menlo metrics" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    try std.testing.expectEqual(@as(u32, 16), face.metrics.cell_width);
    try std.testing.expect(face.metrics.cell_height > face.metrics.baseline);
    try std.testing.expect(face.metrics.underline_offset > face.metrics.baseline);
    try std.testing.expect(face.metrics.underline_offset + face.metrics.underline_thickness <= face.metrics.cell_height);
    try std.testing.expect(face.metrics.strikethrough_offset < face.metrics.baseline);
    try std.testing.expectError(error.FontNotFound, Face.init("No Such Font upaa", 26));
}

test "fallbacks become the cascade list, skipping fonts that are not installed" {
    const face = try Face.init("Menlo\nNo Such Font upaa\nApple Color Emoji", 26);
    defer face.deinit();
    try std.testing.expectEqual(@as(u32, 16), face.metrics.cell_width);
    for (face.variants) |variant| {
        const cascade: c.CFArrayRef = @ptrCast(c.CTFontCopyAttribute(variant.font, c.kCTFontCascadeListAttribute));
        try std.testing.expect(cascade != null);
        defer c.CFRelease(cascade);
        try std.testing.expectEqual(@as(c.CFIndex, 1), c.CFArrayGetCount(cascade));
    }
    try std.testing.expectError(error.FontNotFound, Face.init("No Such Font upaa\nMenlo", 26));
}

test "each style is the family's own member, or the plain font for the atlas to complete" {
    const bold: usize = @as(u2, @bitCast(Style{ .bold = true }));
    const italic: usize = @as(u2, @bitCast(Style{ .italic = true }));
    const both: usize = @as(u2, @bitCast(Style{ .bold = true, .italic = true }));

    // Menlo has all four.
    const menlo = try Face.init("Menlo", 26);
    defer menlo.deinit();
    for (menlo.variants, 0..) |variant, i| {
        try std.testing.expect(!variant.embolden and !variant.slant);
        const traits = c.CTFontGetSymbolicTraits(variant.font);
        try std.testing.expectEqual(i & bold != 0, traits & bold_trait != 0);
        try std.testing.expectEqual(i & italic != 0, traits & italic_trait != 0);
    }

    // Monaco has only the plain one.
    const monaco = try Face.init("Monaco", 26);
    defer monaco.deinit();
    try std.testing.expect(!monaco.variants[0].embolden and !monaco.variants[0].slant);
    try std.testing.expect(monaco.variants[bold].embolden and !monaco.variants[bold].slant);
    try std.testing.expect(!monaco.variants[italic].embolden and monaco.variants[italic].slant);
    try std.testing.expect(monaco.variants[both].embolden and monaco.variants[both].slant);
}
