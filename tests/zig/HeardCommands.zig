const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;

/// What on_command says of the shell's commands, a line for each: "started", or the exit code and what was typed.
const HeardCommands = @This();

text: [1024]u8 = undefined,
len: usize = 0,
/// How long the last one that ended ran.
ran_ms: u64 = 0,

pub fn callbacks(self: *HeardCommands) Session.Callbacks {
    return .{ .userdata = self, .on_command = &hear };
}

fn hear(userdata: ?*anyopaque, typed_ptr: ?[*]const u8, typed_len: usize, code: i32, ran_ms: u64) callconv(.c) void {
    const self: *HeardCommands = @ptrCast(@alignCast(userdata.?));
    const line = if (typed_ptr) |typed|
        std.fmt.bufPrint(self.text[self.len..], "{d} {s}\n", .{ code, typed[0..typed_len] })
    else
        std.fmt.bufPrint(self.text[self.len..], "started\n", .{});
    self.len += (line catch unreachable).len;
    self.ran_ms = ran_ms;
}

/// Waits until session has told of these, and of no others before them.
pub fn waitFor(self: *HeardCommands, session: *Session, expected: []const u8) !void {
    var heard: [1024]u8 = undefined;
    var n: usize = 0;
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        // on_command is called with the lock held.
        session.lock();
        n = self.len;
        @memcpy(heard[0..n], self.text[0..n]);
        session.unlock();
        if (n >= expected.len) break;
        _ = c.usleep(10 * 1000);
    }
    try std.testing.expectEqualStrings(expected, heard[0..n]);
}
