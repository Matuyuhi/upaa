//! upaa's own version (version.zig): reading one, and which of two is newer.
const std = @import("std");
const core = @import("core");
const version = core.version;
const current = version.current;
const isNewer = version.isNewer;
const parse = version.parse;

test "parse" {
    try std.testing.expectEqual([3]u32{ 1, 20, 3 }, parse("v1.20.3").?);
    try std.testing.expectEqual([3]u32{ 0, 1, 0 }, parse("0.1.0").?);
    try std.testing.expect(parse("1.2") == null);
    try std.testing.expect(parse("1.2.3.4") == null);
    try std.testing.expect(parse("1.2.x") == null);
    try std.testing.expect(parse("") == null);
}

test "isNewer compares numerically against the current version" {
    const ours = parse(current).?;
    var buf: [64]u8 = undefined;
    const next_patch = try std.fmt.bufPrint(&buf, "v{d}.{d}.{d}", .{ ours[0], ours[1], ours[2] + 1 });
    try std.testing.expect(isNewer(next_patch));
    const next_major = try std.fmt.bufPrint(&buf, "{d}.0.0", .{ours[0] + 1});
    try std.testing.expect(isNewer(next_major));
    try std.testing.expect(!isNewer(current));
    try std.testing.expect(!isNewer("not-a-version"));
}
