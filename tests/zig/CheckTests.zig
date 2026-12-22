//! What may open of the links a program prints (link/Check.zig).
const std = @import("std");
const Check = @import("core").Check;

test "a backslash before the path is refused, and one after it is not" {
    const trusted = "example.com\nexample.org";
    for ([_]struct { []const u8, Check.Verdict, []const u8 }{
        .{ "https://example.com\\@example.org/", .refuse, "" },
        .{ "https://example.com\\", .refuse, "" },
        .{ "https://example.com/a\\b", .open, "example.com" },
        .{ "https://example.com?a\\b#c\\d", .open, "example.com" },
    }) |case| {
        const address, const verdict, const host = case;
        var result: Check.Result = undefined;
        Check.run(address, trusted, &result);
        try std.testing.expectEqual(verdict, result.verdict);
        try std.testing.expectEqualStrings(host, std.mem.sliceTo(&result.host, 0));
    }
}
