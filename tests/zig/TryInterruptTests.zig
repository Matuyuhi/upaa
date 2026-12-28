//! Temporary (#768): when a Control-C is lost. Taken out before the review.
const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;
const waitForPrograms = @import("waitForPrograms.zig").waitForPrograms;

fn isAtPrompt(self: *Session, wanted: bool, limit_ms: usize) bool {
    for (0..limit_ms) |_| {
        if (self.pty.atPrompt() == wanted) return true;
        _ = c.usleep(1000);
    }
    return false;
}

const Sent = enum { as_soon_as_the_prompt_is_left, once_a_program_is_in_the_foreground, once_the_program_runs };

fn send(when: Sent) !void {
    var works: usize = 0;
    var lost: usize = 0;
    var lost_before_foreground: usize = 0;
    var before_foreground: usize = 0;
    var echoed: usize = 0;
    var second_works: usize = 0;
    for (0..300) |_| {
        if (lost == 10) break;
        const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "exec /bin/bash" });
        defer self.destroy();
        if (!isAtPrompt(self, true, 5000)) return error.NoPrompt;
        self.write("sleep 60\n");
        for (0..3_000_000) |_| {
            if (!self.pty.atPrompt()) break;
        }
        switch (when) {
            .as_soon_as_the_prompt_is_left => {},
            .once_a_program_is_in_the_foreground => for (0..3_000_000) |_| {
                if (self.pty.foreground() != null) break;
            },
            .once_the_program_runs => try waitForPrograms(self, "sleep\n"),
        }
        const early = self.pty.foreground() == null;
        before_foreground += @intFromBool(early);
        self.write("\x03");
        if (isAtPrompt(self, true, 1000)) {
            works += 1;
            continue;
        }
        lost += 1;
        lost_before_foreground += @intFromBool(early);
        var out: [4096]u8 = undefined;
        const n = self.plainText(&out) orelse 0;
        echoed += @intFromBool(std.mem.indexOf(u8, out[0..@min(n, out.len)], "^C") != null);
        waitForPrograms(self, "sleep\n") catch {};
        self.write("\x03");
        second_works += @intFromBool(isAtPrompt(self, true, 1000));
    }
    std.debug.print("RESULT sent {s}: works {}, lost {}, sent before the foreground {} (lost {}), ^C shown when lost {}, a second one works {}\n", .{
        @tagName(when), works, lost, before_foreground, lost_before_foreground, echoed, second_works,
    });
}

/// The steps of the test that failed, as it was and as it is now, and which of them did not come.
fn steps(waits: bool) !void {
    const typed = [_]struct { []const u8, bool, []const u8 }{
        .{ "\n", true, "" }, .{ "read line\n", false, "" }, .{ "\n", true, "" }, .{ "sleep 60\n", false, "sleep\n" }, .{ "\x03", true, "" },
    };
    var failed: [typed.len]usize = @splat(0);
    var runs: usize = 0;
    for (0..300) |_| {
        runs += 1;
        const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "sh -c 'read _'; exec /bin/bash" });
        defer self.destroy();
        for (typed, 0..) |step, index| {
            self.write(step[0]);
            if (waits) try waitForPrograms(self, step[2]);
            if (isAtPrompt(self, step[1], 3000)) continue;
            failed[index] += 1;
            break;
        }
    }
    std.debug.print("RESULT steps of the test, waits for the program {}: {} runs, failed at each step {any}\n", .{ waits, runs, failed });
}

/// The other test that sends a Control-C, with what it types after it.
fn followed(line: []const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "exec /bin/sh" });
    defer self.destroy();
    var failed: usize = 0;
    for (0..60) |_| {
        self.write(line);
        try waitForPrograms(self, "sleep\n");
        self.write("\x03kill $!\n");
        waitForPrograms(self, "") catch {
            failed += 1;
            self.write("\x03kill $!\n");
            try waitForPrograms(self, "");
        };
    }
    std.debug.print("RESULT Control-C and kill after {s}: 60 times, failed {}\n", .{ line[0 .. line.len - 1], failed });
}

test "temporary: when a Control-C is lost (#768)" {
    for ([_]Sent{ .as_soon_as_the_prompt_is_left, .once_a_program_is_in_the_foreground, .once_the_program_runs }) |when| try send(when);
    try steps(false);
    try steps(true);
    try followed("sleep 60\n");
    try followed("sleep 60 &\n");
    return error.OnlyToShowTheResults;
}
