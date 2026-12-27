//! The glyph atlas (Atlas.zig): glyphs drawn once, their styles, and what happens when it is full.
const std = @import("std");
const core = @import("core");
const Face = core.Face;
const Atlas = core.Atlas;
const size = Atlas.size;
const Glyph = Atlas.Glyph;

fn inkSum(atlas: Atlas, glyph: Glyph) u64 {
    var sum: u64 = 0;
    for (0..glyph.height) |dy| {
        const row = atlas.pixels[(glyph.y + dy) * size + glyph.x ..][0..glyph.width];
        for (row) |p| sum += p;
    }
    return sum;
}

test "glyphs are drawn once and cached" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    const a = atlas.get(face, "A");
    try std.testing.expect(a.width > 0 and a.height > 0);
    try std.testing.expect(inkSum(atlas, a) > 0);
    const generation = atlas.generation;
    try std.testing.expectEqual(a, atlas.get(face, "A"));
    try std.testing.expectEqual(generation, atlas.generation);

    // Menlo has no kana, so this also checks the fallback font. Full-width characters are wider than one cell.
    const kana = atlas.get(face, "\u{3042}");
    try std.testing.expect(inkSum(atlas, kana) > 0);
    try std.testing.expect(kana.width > face.metrics.cell_width);

    // A decomposed dakuten (ka + U+3099, as in macOS file names) is drawn as one glyph with more ink than ka alone.
    const ka = atlas.get(face, "\u{304B}");
    const ga = atlas.get(face, "\u{304B}\u{3099}");
    try std.testing.expect(inkSum(atlas, ga) > inkSum(atlas, ka));
    try std.testing.expect(ga.width < 2 * face.metrics.cell_width + 4);

    try std.testing.expectEqual(@as(u16, 0), atlas.get(face, " ").width);
}

test "braille is drawn as dots that fill the cell" {
    const face = try Face.init("Menlo", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    const one = atlas.get(face, "\u{2801}");
    const all = atlas.get(face, "\u{28FF}");
    try std.testing.expectEqual(@as(u16, @intCast(face.metrics.cell_width)), all.width);
    try std.testing.expectEqual(@as(u16, @intCast(face.metrics.cell_height)), all.height);
    try std.testing.expect(inkSum(atlas, one) > 0);
    try std.testing.expectEqual(8 * inkSum(atlas, one), inkSum(atlas, all));
}

test "a glyph that does not fit marks the atlas full, and clear makes room again" {
    // Cells this large fill the atlas after a few dozen glyphs.
    const face = try Face.init("Menlo", 400);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    var bits: u8 = 1;
    while (!atlas.full) : (bits += 1) _ = atlas.get(face, &.{ 0xE2, 0xA0 | (bits >> 6), 0x80 | (bits & 0x3F) });
    try std.testing.expectEqual(@as(u16, 0), atlas.get(face, "\u{28FF}").width);
    try std.testing.expectEqual(@as(u16, 0), atlas.styled(face, .{ .bold = true }, "✅").glyph.width);
    atlas.clear();
    try std.testing.expect(!atlas.full);
    try std.testing.expect(atlas.get(face, "\u{28FF}").width > 0);
    try std.testing.expect(atlas.styled(face, .{ .bold = true }, "✅").glyph.width > 0);
}

test "the rows with glyphs go down the image as it fills, and clear leaves nothing in them" {
    const face = try Face.init("Menlo", 200);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    var open: u32 = 0;
    // Enough large letters for more than one row of them.
    for ("ABCDEFGHIJKLMNOPQRSTUVWXYZ") |letter| {
        const glyph = atlas.get(face, &.{letter});
        const rows = atlas.rows();
        // The letter is in the part that is open since the last one, and the image is blank below it.
        try std.testing.expect(glyph.y >= open and glyph.y + glyph.height <= rows.end);
        try std.testing.expect(std.mem.allEqual(u8, atlas.pixels[rows.end * size ..], 0));
        open = rows.open;
    }
    try std.testing.expect(open > 1);
    atlas.clear();
    try std.testing.expect(std.mem.allEqual(u8, atlas.pixels, 0));
    try std.testing.expect(atlas.rows().end <= open);
}

test "bold and italic are drawn with the family's own fonts, or made from the plain one" {
    var atlas = try Atlas.init();
    defer atlas.deinit();

    // Menlo has all four; Monaco only the plain one.
    for ([_][*:0]const u8{ "Menlo", "Monaco" }) |name| {
        atlas.clear();
        const face = try Face.init(name, 26);
        defer face.deinit();
        const plain = atlas.get(face, "H");
        const bold = atlas.styled(face, .{ .bold = true }, "H").glyph;
        const italic = atlas.styled(face, .{ .italic = true }, "H").glyph;
        const both = atlas.styled(face, .{ .bold = true, .italic = true }, "H").glyph;
        try std.testing.expectEqual(plain, atlas.styled(face, .{}, "H").glyph);
        try std.testing.expectEqual(bold, atlas.styled(face, .{ .bold = true }, "H").glyph);
        // Bold has more ink, and italic leans, so it is wider.
        try std.testing.expect(inkSum(atlas, bold) > inkSum(atlas, plain));
        try std.testing.expect(inkSum(atlas, both) > inkSum(atlas, italic));
        try std.testing.expect(italic.width > plain.width);
        try std.testing.expect(both.width > bold.width);
        // The ink stays inside the image: none on its edges.
        for ([_]Glyph{ bold, italic, both }) |glyph| {
            const x: usize = glyph.x;
            const y: usize = glyph.y;
            var edge: u64 = 0;
            for (0..glyph.width) |dx| edge += @as(u64, atlas.pixels[y * size + x + dx]) + atlas.pixels[(y + glyph.height - 1) * size + x + dx];
            for (0..glyph.height) |dy| edge += @as(u64, atlas.pixels[(y + dy) * size + x]) + atlas.pixels[(y + dy) * size + x + glyph.width - 1];
            try std.testing.expectEqual(@as(u64, 0), edge);
        }
    }
}

test "an emoji keeps its own colors, over two cells, the same in every style (#697)" {
    var atlas = try Atlas.init();
    defer atlas.deinit();

    // Menlo has bold and italic; for Monaco they are made from the plain one.
    for ([_][*:0]const u8{ "Menlo", "Monaco" }) |name| {
        atlas.clear();
        const face = try Face.init(name, 26);
        defer face.deinit();
        // The channel each has the most of: red, green or blue.
        for ([_][]const u8{ "🟥", "🟩", "🟦" }, 0..) |square, most| {
            errdefer std.debug.print("{s} in {s}\n", .{ square, name });
            const image = atlas.styled(face, .{}, square);
            try std.testing.expect(image.has_color);
            try std.testing.expectEqual(2 * face.metrics.cell_width, image.glyph.width);
            try std.testing.expectEqual(face.metrics.cell_height, image.glyph.height);
            var sums: [3]u64 = undefined;
            for (&sums, 0..) |*sum, channel| {
                var part = image.glyph;
                part.x += @intCast(channel * part.width);
                sum.* = inkSum(atlas, part);
            }
            for (sums, 0..) |sum, channel| if (channel != most) try std.testing.expect(sums[most] > sum);
            try std.testing.expectEqual(image, atlas.styled(face, .{ .bold = true, .italic = true }, square));
        }
    }
}

test "a character is an emoji only where the terminal gives it two cells (#697)" {
    // An emoji font as the fallback, which has them as emoji alone.
    const face = try Face.init("Menlo\nApple Color Emoji", 26);
    defer face.deinit();
    var atlas = try Atlas.init();
    defer atlas.deinit();

    // The first two are what Claude Code prints as a bullet and while it works. U+FE0E asks for text, U+FE0F for an emoji.
    for ([_][]const u8{ "⏺", "✳", "⚠", "❤", "✔", "✅\u{FE0E}" }) |text| {
        errdefer std.debug.print("{s}\n", .{text});
        try std.testing.expect(!atlas.styled(face, .{}, text).has_color);
        try std.testing.expect(atlas.get(face, text).width > 0);
    }
    for ([_][]const u8{ "⏺\u{FE0F}", "⚠\u{FE0F}", "✅", "👍🏽", "🇯🇵", "👨‍👩‍👧", "1\u{FE0F}\u{20E3}" }) |text| {
        errdefer std.debug.print("{s}\n", .{text});
        try std.testing.expect(atlas.styled(face, .{}, text).has_color);
    }
}
