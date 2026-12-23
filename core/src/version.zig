//! upaa's own version. The value comes from .version in build.zig.zon.
const std = @import("std");
const build_options = @import("build_options");

pub const current: [:0]const u8 = build_options.version ++ "";

/// True if candidate ("v0.2.0" or "0.2.0" form) is newer than the current version. False if it cannot be parsed.
pub fn isNewer(candidate: []const u8) bool {
    const theirs = parse(candidate) orelse return false;
    const ours = parse(current) orelse return false;
    for (theirs, ours) |a, b| {
        if (a != b) return a > b;
    }
    return false;
}

pub fn parse(text: []const u8) ?[3]u32 {
    const digits = if (text.len > 0 and text[0] == 'v') text[1..] else text;
    var parts: [3]u32 = undefined;
    var it = std.mem.splitScalar(u8, digits, '.');
    for (&parts) |*part| {
        part.* = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null;
    }
    if (it.next() != null) return null;
    return parts;
}
