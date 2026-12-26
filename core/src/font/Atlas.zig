//! Keeps glyphs packed into one 8-bit image, which the Swift side turns into a Metal texture. A glyph is its density, which
//! the shader draws in the text's color. An emoji has colors of its own (#697): its red, green, blue and alpha are four such
//! images side by side, so that it needs no second image and no second texture.
const Atlas = @This();

const std = @import("std");
const c = @import("apple");
const Cluster = @import("../term/Cluster.zig");
const Face = @import("Face.zig");

const alloc = std.heap.c_allocator;

pub const size = 2048;

/// size x size. Rows run from top to bottom. Those no glyph has reached yet (rows) have never been written, so macOS has
/// given no memory for them.
pixels: []u8,
/// For each Face.Style, keyed by the cell's text (one grapheme cluster, UTF-8). The keys are owned by the atlas.
glyphs: [Face.styles]std.StringHashMapUnmanaged(Image) = @splat(.empty),
/// Where the next glyph goes (placed left to right on a shelf; moves to the next shelf when full).
cursor_x: u32 = 1,
cursor_y: u32 = 1,
shelf_height: u32 = 0,
/// Increases each time the image changes. The Swift side watches this to update the texture.
generation: u64 = 1,
/// How many times clear() has run. Glyphs then get new places, so the Swift side starts a new texture.
clears: u64 = 0,
/// A glyph did not fit. clear() makes room again (the renderer does it, then draws the frame again).
full: bool = false,

pub const Glyph = extern struct {
    /// Position and size in the atlas, for one with its own colors those of its red. Size 0 means nothing to draw (e.g. a
    /// blank).
    x: u16 = 0,
    y: u16 = 0,
    width: u16 = 0,
    height: u16 = 0,
    /// From the top-left of the cell to the top-left of the glyph image.
    offset_x: i16 = 0,
    offset_y: i16 = 0,
};

/// A glyph, and whether it has its own colors (Cell.Flags.color).
pub const Image = struct { glyph: Glyph = .{}, has_color: bool = false };

/// How Ghostty draws an emoji: as large as fits into its cells, in their middle, with this much of their width free on
/// each side.
const emoji_cells = 2;
const emoji_margin = 0.025;
/// Red, green, blue and alpha.
const channels = 4;

pub fn init() error{OutOfMemory}!Atlas {
    const pixels: [*]u8 = @ptrCast(std.c.calloc(size, size) orelse return error.OutOfMemory);
    return .{ .pixels = pixels[0 .. size * size] };
}

pub fn deinit(atlas: *Atlas) void {
    atlas.clear();
    for (&atlas.glyphs) |*glyphs| glyphs.deinit(alloc);
    std.c.free(atlas.pixels.ptr);
}

/// Which rows have glyphs.
pub const Rows = extern struct {
    /// Glyphs come from here on; the rows before stay as they are until the next clear.
    open: u32,
    /// Nothing is drawn from here on.
    end: u32,
};

pub fn rows(atlas: Atlas) Rows {
    return .{ .open = atlas.cursor_y, .end = atlas.cursor_y + atlas.shelf_height };
}

/// Forgets every glyph, for a new font.
pub fn clear(atlas: *Atlas) void {
    for (&atlas.glyphs) |*glyphs| {
        var keys = glyphs.keyIterator();
        while (keys.next()) |key| alloc.free(key.*);
        glyphs.clearRetainingCapacity();
    }
    @memset(atlas.pixels[0 .. atlas.rows().end * size], 0);
    atlas.cursor_x = 1;
    atlas.cursor_y = 1;
    atlas.shelf_height = 0;
    atlas.full = false;
    atlas.generation += 1;
    atlas.clears += 1;
}

/// text is one cell's grapheme cluster (UTF-8). New text is drawn here on first use.
/// Text that cannot be drawn, or that does not fit (setting full), gets an empty glyph.
pub fn get(atlas: *Atlas, face: Face, text: []const u8) Glyph {
    return atlas.styled(face, .{}, text).glyph;
}

/// get, in bold or italic (#309), and whether it has its own colors.
pub fn styled(atlas: *Atlas, face: Face, style: Face.Style, text: []const u8) Image {
    const glyphs = &atlas.glyphs[@as(u2, @bitCast(style))];
    if (glyphs.get(text)) |image| return image;
    const image = (if (brailleBits(text)) |bits| atlas.drawBraille(face.metrics, bits) else atlas.rasterize(face, style, text)) orelse Image{};
    // One that did not fit is not kept, so it is drawn once the atlas has room again.
    if (image.glyph.width == 0 and atlas.full) return image;
    const key = alloc.dupe(u8, text) catch return image;
    glyphs.put(alloc, key, image) catch alloc.free(key);
    return image;
}

/// Draws text with a CTLine, so CoreText composes combining marks and picks a fallback font for characters the face lacks.
/// Where the family lacks the style, the outline is drawn as well for bold, and the glyph leans for italic
/// (Face.Variant), fallback fonts included.
fn rasterize(atlas: *Atlas, face: Face, style: Face.Style, text: []const u8) ?Image {
    const variant = face.variants[@as(u2, @bitCast(style))];
    const str = c.CFStringCreateWithBytes(null, text.ptr, @intCast(text.len), c.kCFStringEncodingUTF8, 0) orelse return null;
    defer c.CFRelease(str);
    // A negative stroke width, in percent of the font size, draws the outline over the filled glyph.
    const percent = 100;
    const outline: f64 = -percent * Face.bold_outline;
    const stroke = c.CFNumberCreate(null, c.kCFNumberDoubleType, &outline) orelse return null;
    defer c.CFRelease(stroke);
    var keys = [_]?*const anyopaque{ c.kCTFontAttributeName, c.kCTStrokeWidthAttributeName };
    var values = [_]?*const anyopaque{ variant.font, stroke };
    const attrs = c.CFDictionaryCreate(null, &keys, &values, @intCast(if (variant.embolden) keys.len else 1), &c.kCFTypeDictionaryKeyCallBacks, &c.kCFTypeDictionaryValueCallBacks) orelse return null;
    defer c.CFRelease(attrs);
    const attributed = c.CFAttributedStringCreate(null, str, attrs) orelse return null;
    defer c.CFRelease(attributed);
    const line = c.CTLineCreateWithAttributedString(attributed) orelse return null;
    defer c.CFRelease(line);

    const rect = c.CTLineGetBoundsWithOptions(line, c.kCTLineBoundsUseGlyphPathBounds);
    if (rect.size.width <= 0 or rect.size.height <= 0) return Image{};
    // An emoji looks the same in every style.
    if (isEmoji(text, line)) return if (style == Face.Style{}) atlas.rasterizeColor(line, rect, face.metrics) else atlas.styled(face, .{}, text);

    // Pixel range enclosing the glyph, in baseline-origin upward coordinates. Expand by 1 on each side for the
    // antialiasing bleed, by half the outline where it is drawn, and sideways by how far the bottom and the top lean.
    const grow: i32 = 1 + if (variant.embolden) @as(i32, @intFromFloat(@ceil(Face.bold_outline * c.CTFontGetSize(variant.font) / 2))) else 0;
    const lean: f64 = if (variant.slant) Face.lean else 0;
    const top = rect.origin.y + rect.size.height;
    const x0: i32 = @as(i32, @intFromFloat(@floor(rect.origin.x + lean * rect.origin.y))) - grow;
    const y0: i32 = @as(i32, @intFromFloat(@floor(rect.origin.y))) - grow;
    const x1: i32 = @as(i32, @intFromFloat(@ceil(rect.origin.x + rect.size.width + lean * top))) + grow;
    const y1: i32 = @as(i32, @intFromFloat(@ceil(top))) + grow;
    const width: u32 = @intCast(x1 - x0);
    const height: u32 = @intCast(y1 - y0);

    const pos = atlas.reserve(width, height) orelse return null;

    // Use the corresponding part of the atlas directly as the drawing target.
    const ctx = c.CGBitmapContextCreate(
        atlas.pixels.ptr + pos.y * size + pos.x,
        width,
        height,
        8,
        size,
        null,
        c.kCGImageAlphaOnly,
    ) orelse return null;
    defer c.CGContextRelease(ctx);
    c.CGContextSetShouldAntialias(ctx, true);
    c.CGContextSetShouldSmoothFonts(ctx, false);
    // Round corners keep the outline within half its width of the glyph.
    c.CGContextSetLineJoin(ctx, c.kCGLineJoinRound);
    // Leans about the baseline, which is -y0 above the bottom of the image.
    if (variant.slant) c.CGContextConcatCTM(ctx, .{ .a = 1, .b = 0, .c = lean, .d = 1, .tx = lean * @as(f64, @floatFromInt(y0)), .ty = 0 });
    c.CGContextSetTextPosition(ctx, @floatFromInt(-x0), @floatFromInt(-y0));
    c.CTLineDraw(line, ctx);

    atlas.generation += 1;
    return .{ .glyph = .{
        .x = @intCast(pos.x),
        .y = @intCast(pos.y),
        .width = @intCast(width),
        .height = @intCast(height),
        .offset_x = @intCast(x0),
        .offset_y = @intCast(@as(i32, @intCast(face.metrics.baseline)) - y1),
    } };
}

/// Draws a line that has its own colors, whose glyphs are in rect, over the cells of an emoji.
fn rasterizeColor(atlas: *Atlas, line: c.CTLineRef, rect: c.CGRect, metrics: Face.Metrics) ?Image {
    const width = emoji_cells * metrics.cell_width;
    const height = metrics.cell_height;
    const pixels = alloc.alloc([channels]u8, width * height) catch return null;
    defer alloc.free(pixels);
    @memset(pixels, @splat(0));
    // The screen's colors are sRGB too.
    const space = c.CGColorSpaceCreateWithName(c.kCGColorSpaceSRGB) orelse return null;
    defer c.CGColorSpaceRelease(space);
    const ctx = c.CGBitmapContextCreate(pixels.ptr, width, height, 8, width * channels, space, c.kCGImageAlphaPremultipliedLast) orelse return null;
    defer c.CGContextRelease(ctx);
    const w: f64 = @floatFromInt(width);
    const h: f64 = @floatFromInt(height);
    const scale = @min(w * (1 - 2 * emoji_margin) / rect.size.width, h / rect.size.height);
    c.CGContextTranslateCTM(ctx, w / 2, h / 2);
    c.CGContextScaleCTM(ctx, scale, scale);
    c.CGContextSetTextPosition(ctx, -(rect.origin.x + rect.size.width / 2), -(rect.origin.y + rect.size.height / 2));
    c.CTLineDraw(line, ctx);

    const pos = atlas.reserve(channels * width, height) orelse return null;
    for (0..height) |y| for (pixels[y * width ..][0..width], 0..) |pixel, x| for (pixel, 0..) |value, channel| {
        atlas.pixels[(pos.y + y) * size + pos.x + channel * width + x] = value;
    };
    atlas.generation += 1;
    return .{ .glyph = .{ .x = @intCast(pos.x), .y = @intCast(pos.y), .width = @intCast(width), .height = @intCast(height) }, .has_color = true };
}

/// Whether text is shown as an emoji: the terminal gives those two cells. The rest are text also where only an emoji font
/// has them, such as the bullet Claude Code prints (U+23FA).
fn isEmoji(text: []const u8, line: c.CTLineRef) bool {
    const cluster = Cluster.first(text) orelse return false;
    return cluster.width == emoji_cells and hasColor(line);
}

/// Whether one of the line's fonts has glyphs with their own colors, as Apple Color Emoji does.
fn hasColor(line: c.CTLineRef) bool {
    const runs = c.CTLineGetGlyphRuns(line);
    var i: c.CFIndex = 0;
    while (i < c.CFArrayGetCount(runs)) : (i += 1) {
        const attrs = c.CTRunGetAttributes(@ptrCast(c.CFArrayGetValueAtIndex(runs, i)));
        const font = c.CFDictionaryGetValue(attrs, c.kCTFontAttributeName) orelse continue;
        if (c.CTFontGetSymbolicTraits(@ptrCast(font)) & color_trait != 0) return true;
    }
    return false;
}
const color_trait: c.CTFontSymbolicTraits = c.kCTFontTraitColorGlyphs;

/// Braille (U+2800 to U+28FF) is drawn here as square dots in a 2 x 4 grid filling the cell, not with a font:
/// fonts draw small dots with gaps between lines, so pictures made of braille fall apart into stripes.
fn drawBraille(atlas: *Atlas, metrics: Face.Metrics, bits: u8) ?Image {
    const w = metrics.cell_width;
    const h = metrics.cell_height;
    const pos = atlas.reserve(w, h) orelse return null;
    // Bit i of the codepoint is the dot at dots[i] (column, row).
    const dots = [8][2]u32{ .{ 0, 0 }, .{ 0, 1 }, .{ 0, 2 }, .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 0, 3 }, .{ 1, 3 } };
    const side = @max(1, @min(w / 2, h / 4) * 5 / 9);
    for (dots, 0..) |dot, i| {
        if (bits & (@as(u8, 1) << @intCast(i)) == 0) continue;
        const x = (2 * dot[0] + 1) * w / 4 - side / 2;
        const y = (2 * dot[1] + 1) * h / 8 - side / 2;
        for (0..side) |dy| @memset(atlas.pixels[(pos.y + y + dy) * size + pos.x + x ..][0..side], 255);
    }
    atlas.generation += 1;
    return .{ .glyph = .{ .x = @intCast(pos.x), .y = @intCast(pos.y), .width = @intCast(w), .height = @intCast(h) } };
}

fn brailleBits(text: []const u8) ?u8 {
    if (text.len != 3 or text[0] != 0xE2 or text[1] & 0xFC != 0xA0) return null;
    return (text[1] & 0x03) << 6 | (text[2] & 0x3F);
}

/// Reserve 1 pixel between glyphs so that neighbors do not show through each other.
fn reserve(atlas: *Atlas, width: u32, height: u32) ?struct { x: u32, y: u32 } {
    if (width + 2 > size) return null;
    if (atlas.cursor_x + width + 1 > size) {
        atlas.cursor_x = 1;
        atlas.cursor_y += atlas.shelf_height + 1;
        atlas.shelf_height = 0;
    }
    if (atlas.cursor_y + height + 1 > size) {
        atlas.full = true;
        return null;
    }
    const pos = .{ .x = atlas.cursor_x, .y = atlas.cursor_y };
    atlas.cursor_x += width + 1;
    atlas.shelf_height = @max(atlas.shelf_height, height);
    return .{ .x = pos.x, .y = pos.y };
}
