//! One monospace font with its fallbacks, in its four styles, and the cell dimensions determined by it.
const Face = @This();

const std = @import("std");
const c = @import("apple");

/// The font for each Style, the plain one first.
variants: [styles]Variant,
metrics: Metrics,

/// How a cell's text is styled (SGR 1 and 3). Its bits are the index into variants.
pub const Style = packed struct(u2) { bold: bool = false, italic: bool = false };
pub const styles = 1 << @bitSizeOf(Style);

pub const Variant = struct {
    font: c.CTFontRef,
    /// The family has no bold or no italic member, so the atlas makes it from this font (#309), as Ghostty does:
    /// bold by drawing the outline as well, bold_outline of the font size thick, and italic by leaning the glyph
    /// by lean for each unit it rises.
    embolden: bool,
    slant: bool,
};
pub const bold_outline = 1.0 / 14.0;
/// The tangent of 15 degrees.
pub const lean = 0.267949;

const bold_trait: c.CTFontSymbolicTraits = c.kCTFontTraitBold;
const italic_trait: c.CTFontSymbolicTraits = c.kCTFontTraitItalic;

pub const Metrics = extern struct {
    cell_width: u32,
    cell_height: u32,
    /// From the top of the cell to the baseline.
    baseline: u32,
    /// From the top of the cell to the top of the underline, and the underline thickness.
    underline_offset: u32,
    underline_thickness: u32,
    /// From the top of the cell to the top of the line through the text, as thick as the underline: it crosses the
    /// middle of the lowercase letters.
    strikethrough_offset: u32,
};

/// names is the font, then its fallbacks, one per line. CoreText tries the fallbacks, in order, for characters the font
/// lacks (such as Nerd Font icons) before the system's own. Fallbacks that are not installed are skipped.
/// size_px is the pixel size after multiplying by the scale factor (2 for Retina).
pub fn init(names: [*:0]const u8, size_px: f64) error{FontNotFound}!Face {
    var lines = std.mem.splitScalar(u8, std.mem.span(names), '\n');
    const plain = try named(lines.first(), size_px);
    defer c.CFRelease(plain);
    const cascade = fallbacks(&lines, size_px);
    defer if (cascade != null) c.CFRelease(cascade);
    var variants: [styles]Variant = undefined;
    for (&variants, 0..) |*variant, i| variant.* = styled(plain, @bitCast(@as(u2, @intCast(i))), cascade, size_px);
    const font = variants[0].font;

    // Monospace font, so the advance width is the same for every character.
    var units = [_]c.UniChar{'M'};
    var glyphs = [_]c.CGGlyph{0};
    _ = c.CTFontGetGlyphsForCharacters(font, &units, &glyphs, 1);
    var advance: c.CGSize = undefined;
    _ = c.CTFontGetAdvancesForGlyphs(font, c.kCTFontOrientationHorizontal, &glyphs, &advance, 1);

    const ascent = @ceil(c.CTFontGetAscent(font));
    const descent = @ceil(c.CTFontGetDescent(font));
    const leading = @ceil(c.CTFontGetLeading(font));
    const cell_height: u32 = @intFromFloat(ascent + descent + leading);
    const baseline: u32 = @intFromFloat(ascent + @floor(leading / 2));
    const thickness: u32 = @max(1, @as(u32, @intFromFloat(@round(c.CTFontGetUnderlineThickness(font)))));
    // CoreText's underline position is negative downward from the baseline. Keep it within the cell.
    const below: u32 = @intFromFloat(@max(1, @round(-c.CTFontGetUnderlinePosition(font))));
    const middle: u32 = @intFromFloat(@round(c.CTFontGetXHeight(font) / 2));
    return .{
        .variants = variants,
        .metrics = .{
            .cell_width = @intFromFloat(@round(advance.width)),
            .cell_height = cell_height,
            .baseline = baseline,
            .underline_offset = @min(baseline + below, cell_height - thickness),
            .underline_thickness = thickness,
            .strikethrough_offset = baseline -| middle -| thickness / 2,
        },
    };
}

/// The member of plain's family with the style, or the nearest one it has, to be completed by the atlas, with the
/// fallbacks.
fn styled(plain: c.CTFontRef, style: Style, cascade: c.CFArrayRef, size_px: f64) Variant {
    _ = c.CFRetain(plain);
    var font = plain;
    const embolden = style.bold and !take(&font, bold_trait);
    const slant = style.italic and !take(&font, italic_trait);
    return .{ .font = withFallbacks(font, cascade, size_px), .embolden = embolden, .slant = slant };
}

/// Changes font to the member of its family that has the trait as well, if there is one. Returns whether there is.
fn take(font: *c.CTFontRef, trait: c.CTFontSymbolicTraits) bool {
    const member = c.CTFontCreateCopyWithSymbolicTraits(font.*, 0, null, trait, trait) orelse return false;
    if (c.CTFontGetSymbolicTraits(member) & trait == 0) {
        c.CFRelease(member);
        return false;
    }
    c.CFRelease(font.*);
    font.* = member;
    return true;
}

fn named(name: []const u8, size_px: f64) error{FontNotFound}!c.CTFontRef {
    const cf_name = c.CFStringCreateWithBytes(null, name.ptr, @intCast(name.len), c.kCFStringEncodingUTF8, 0) orelse return error.FontNotFound;
    defer c.CFRelease(cf_name);
    const font = c.CTFontCreateWithName(cf_name, size_px, null) orelse return error.FontNotFound;
    // For a name it does not know, CoreText returns some other font instead of failing.
    if (!isNamed(font, cf_name)) {
        c.CFRelease(font);
        return error.FontNotFound;
    }
    return font;
}

/// The fonts named by the remaining lines as a cascade list, null if none of them is installed.
fn fallbacks(lines: anytype, size_px: f64) c.CFArrayRef {
    const cascade = c.CFArrayCreateMutable(null, 0, &c.kCFTypeArrayCallBacks) orelse return null;
    while (lines.next()) |name| {
        const fallback = named(name, size_px) catch continue;
        defer c.CFRelease(fallback);
        const descriptor = c.CTFontCopyFontDescriptor(fallback) orelse continue;
        defer c.CFRelease(descriptor);
        c.CFArrayAppendValue(cascade, descriptor);
    }
    if (c.CFArrayGetCount(cascade) > 0) return cascade;
    c.CFRelease(cascade);
    return null;
}

/// font with the cascade list (fallbacks), if there is one. Takes over font.
fn withFallbacks(font: c.CTFontRef, cascade: c.CFArrayRef, size_px: f64) c.CTFontRef {
    if (cascade == null) return font;
    var keys = [_]?*const anyopaque{c.kCTFontCascadeListAttribute};
    var values = [_]?*const anyopaque{cascade};
    const attrs = c.CFDictionaryCreate(null, &keys, &values, 1, &c.kCFTypeDictionaryKeyCallBacks, &c.kCFTypeDictionaryValueCallBacks) orelse return font;
    defer c.CFRelease(attrs);
    const own = c.CTFontCopyFontDescriptor(font) orelse return font;
    defer c.CFRelease(own);
    const descriptor = c.CTFontDescriptorCreateCopyWithAttributes(own, attrs) orelse return font;
    defer c.CFRelease(descriptor);
    const copy = c.CTFontCreateWithFontDescriptor(descriptor, size_px, null) orelse return font;
    c.CFRelease(font);
    return copy;
}

/// Whether name is the PostScript, family, or full name of font (ignoring case).
fn isNamed(font: c.CTFontRef, name: c.CFStringRef) bool {
    var found = false;
    for ([_]c.CFStringRef{ c.CTFontCopyPostScriptName(font), c.CTFontCopyFamilyName(font), c.CTFontCopyFullName(font) }) |copy| {
        const copied = copy orelse continue;
        defer c.CFRelease(copied);
        if (c.CFStringCompare(copied, name, @intCast(c.kCFCompareCaseInsensitive)) == c.kCFCompareEqualTo) found = true;
    }
    return found;
}

pub fn deinit(face: Face) void {
    for (face.variants) |variant| c.CFRelease(variant.font);
}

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
