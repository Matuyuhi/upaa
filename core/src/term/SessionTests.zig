//! Tests of Session.zig from outside it.
const std = @import("std");
const c = @import("posix");
const Session = @import("Session.zig");

test "what a program sends is counted, and nothing while it is silent (#410)" {
    const session = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf abc; read _; printf defg; read _" });
    defer session.destroy();
    const first = "abc".len;
    try waitForReceived(session, first);

    // The terminal shows the Enter as a new line, then the program goes on.
    session.write("\n");
    try waitForReceived(session, first + "\r\n".len + "defg".len);
}

fn waitForReceived(session: *Session, count: u64) !void {
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        if (session.received.load(.monotonic) == count) return;
        _ = c.usleep(10 * std.time.us_per_ms);
    }
    return error.Timeout;
}
