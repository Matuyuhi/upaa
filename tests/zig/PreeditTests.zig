//! Where the text an input method composes goes on the grid (Preedit.zig).
const std = @import("std");
const Preedit = @import("core").Preedit;

/// A screen of 4 columns and 3 rows, whose cells are 0 to 11.
const cols = 4;
const rows = 3;

test "the screen moves up only for text that does not fit below the cursor (#626)" {
    const cases = [_]struct { []const u8, usize, usize, usize, Preedit.Place }{
        // Nothing, and text that ends in the last column, whose cursor goes on in the next row.
        .{ "", 0, 0, 5, .{ .cursor = 5, .rows_up = 0 } },
        .{ "abc", 3, 0, 5, .{ .cursor = 8, .rows_up = 0 } },
        // A wide character that does not fit in the last column.
        .{ "あ", 3, 0, 3, .{ .cursor = 6, .rows_up = 0 } },
        // The insertion point back at the start, and after characters that make one: a combining dakuten, a heart that
        // U+FE0F makes an emoji, a skin tone, and a family (#698). Nothing for a mark alone.
        .{ "abc", 0, 0, 5, .{ .cursor = 5, .rows_up = 0 } },
        .{ "か\u{3099}b", 6, 0, 4, .{ .cursor = 6, .rows_up = 0 } },
        .{ "❤️", 6, 0, 4, .{ .cursor = 6, .rows_up = 0 } },
        .{ "👍🏽", 8, 0, 4, .{ .cursor = 6, .rows_up = 0 } },
        .{ "👨‍👩‍👧", 18, 0, 4, .{ .cursor = 6, .rows_up = 0 } },
        .{ "\u{3099}", 3, 0, 4, .{ .cursor = 4, .rows_up = 0 } },
        // While a clause is converted there is no cursor, which would need another row here.
        .{ "abcd", 0, 4, 8, .{ .cursor = null, .rows_up = 0 } },
        .{ "abcd", 4, 0, 8, .{ .cursor = 8, .rows_up = 1 } },
        .{ "abcde", 4, 1, 8, .{ .cursor = null, .rows_up = 1 } },
        // Longer than the screen: the row it starts in stays in view, and the rest is cut.
        .{ "0123456789abcdef", 15, 1, 8, .{ .cursor = null, .rows_up = 2 } },
        // A clause past the text's end.
        .{ "ab", 9, 1, 5, .{ .cursor = null, .rows_up = 0 } },
        // Not UTF-8, or cut off in the middle of a character.
        .{ "a\xff", 0, 0, 5, .{ .cursor = 5, .rows_up = 0 } },
        .{ "\xe3\x81", 0, 2, 5, .{ .cursor = null, .rows_up = 0 } },
    };
    for (cases) |case| {
        const text, const selected_start, const selected_len, const start, const expected = case;
        errdefer std.debug.print("in {s} at {d}\n", .{ text, start });
        const preedit: Preedit = .{ .text = text.ptr, .len = text.len, .selected_start = selected_start, .selected_len = selected_len };
        try std.testing.expectEqual(expected, preedit.place(cols, rows, start));
    }
}

test "each character has its cell, and the end the one after the last (#626)" {
    // From the third column on: a fits there, and あ goes to the next row.
    const text = "aあb";
    const preedit: Preedit = .{ .text = text, .len = text.len };
    for ([_][2]usize{ .{ 0, 2 }, .{ 1, 4 }, .{ 2, 6 }, .{ 4, 6 }, .{ text.len, 7 }, .{ 100, 7 } }) |case| {
        try std.testing.expectEqual(case[1], preedit.cellAt(case[0], cols, 2));
    }
}

test "characters that make one are drawn as one (#698)" {
    const preedit: Preedit = .{ .text = "か\u{3099}❤️", .len = "か\u{3099}❤️".len };
    var text = preedit.characters(cols, 0);
    for ([_][]const u8{ "か\u{3099}", "❤️" }) |expected| try std.testing.expectEqualStrings(expected, text.next().?.utf8);
    try std.testing.expectEqual(null, text.next());
}

test "a single column has room for no wide character" {
    const preedit: Preedit = .{ .text = "あa", .len = "あa".len };
    var text = preedit.characters(1, 2);
    const only = text.next().?;
    try std.testing.expectEqualStrings("a", only.utf8);
    try std.testing.expectEqual(2, only.cell);
    try std.testing.expectEqual(null, text.next());
}
