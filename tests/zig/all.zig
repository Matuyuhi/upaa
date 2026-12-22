//! The Zig core's tests, one file for each type (docs/testing.md). zig build test runs the files listed here, and
//! scripts/test.sh fails when one in this folder is not.
comptime {
    _ = @import("CheckTests.zig");
    _ = @import("KeymapTests.zig");
    _ = @import("OutboxTests.zig");
    _ = @import("PtyTests.zig");
    _ = @import("SessionTests.zig");
    _ = @import("UpaaCoreTests.zig");
}
