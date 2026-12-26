//! Which characters are one, and their cells (Cluster.zig). SessionTests has what the terminal gives to more of them.
const std = @import("std");
const core = @import("core");
const Cluster = core.Cluster;

test "the first of a text's characters, with what belongs to it" {
    const cases = [_]struct { []const u8, []const u8, u8 }{
        .{ "ab", "a", 1 },
        .{ "あい", "あ", 2 },
        .{ "か\u{3099}き", "か\u{3099}", 2 },
        .{ "👍🏽b", "👍🏽", 2 },
        .{ "🇯🇵🇯🇵", "🇯🇵", 2 },
        // As text, and as an emoji.
        .{ "⚠a", "⚠", 1 },
        .{ "⚠\u{FE0F}a", "⚠\u{FE0F}", 2 },
        .{ "✅\u{FE0E}a", "✅\u{FE0E}", 1 },
        // A mark alone.
        .{ "\u{3099}", "\u{3099}", 0 },
    };
    for (cases) |case| {
        const text, const expected, const width = case;
        errdefer std.debug.print("{s}\n", .{text});
        const cluster = Cluster.first(text).?;
        try std.testing.expectEqualStrings(expected, text[0..cluster.len]);
        try std.testing.expectEqual(width, cluster.width);
    }
    try std.testing.expectEqual(null, Cluster.first(""));
}
