//! The time, for what the core measures itself (the mascot's poses, how long a program holds the screen).
const std = @import("std");

/// Milliseconds on a clock that only goes forward.
pub fn nowMs() u64 {
    var ts: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.MONOTONIC, &ts);
    return @as(u64, @intCast(ts.sec)) * 1000 + @as(u64, @intCast(ts.nsec)) / std.time.ns_per_ms;
}
