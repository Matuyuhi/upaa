//! The name a program was started by (typed_name.zig), read from what the kernel keeps of how it was started.
const std = @import("std");
const c = @import("posix");
const typed_name = @import("core").typed_name;

const testing = std.testing;

/// What the kernel gives for a program run from path, with the arguments and then the environment in rest.
fn started(comptime count: c_int, comptime path: []const u8, comptime rest: []const u8) []const u8 {
    return comptime &std.mem.toBytes(count) ++ path ++ "\x00\x00\x00\x00" ++ rest;
}

test "the name is what was typed, without its folder, and none when there is nothing to show" {
    for ([_]struct { []const u8, ?[]const u8 }{
        // Typed as a command, by a path, and by one with spaces.
        .{ started(2, "/opt/bin/claude", "claude\x00-c\x00HOME=/me\x00"), "claude" },
        .{ started(1, "../bin/claude", "../bin/claude\x00HOME=/me\x00"), "claude" },
        .{ started(1, "/my tools/run it", "/my tools/run it\x00HOME=/me\x00"), "run it" },
        // A login shell, and a script, which its interpreter runs.
        .{ started(1, "/bin/zsh", "-zsh\x00HOME=/me\x00"), "zsh" },
        .{ started(2, "/bin/sh", "/bin/sh\x00./build.sh\x00HOME=/me\x00"), "sh" },
        // Python, which runs another file than was typed and says so in a variable, and one that does not say.
        .{ started(1, "/lib/Python.app/Python", "/lib/Python.app/Python\x00HOME=/me\x00__PYVENV_LAUNCHER__=/opt/bin/python3\x00"), "python3" },
        .{ started(1, "/lib/Python.app/Python", "/lib/Python.app/Python\x00HOME=/me\x00"), "Python" },
        // Titles that programs wrote over their arguments.
        .{ started(3, "/opt/bin/node", "npm run ./a/b c=d\x00\x00\x00HOME=/me\x00"), "npm" },
        .{ started(1, "/opt/bin/nginx", "nginx: master process nginx\x00HOME=/me\x00"), "nginx" },
        .{ started(1, "/opt/bin/node", " \x00HOME=/me\x00"), null },
        // No arguments, or an empty one, with the environment after it.
        .{ started(0, "/opt/bin/claude", "TOKEN=a/b\x00"), null },
        .{ started(1, "/opt/bin/claude", "\x00TOKEN=a/b\x00"), null },
        .{ started(1, "/opt/bin/claude", "\x00TOKEN=a b\x00"), null },
        // No name, and one that would break a line or write to a terminal.
        .{ started(1, "/opt/bin/claude", "/\x00HOME=/me\x00"), null },
        .{ started(1, "/opt/bin/claude", "-\x00HOME=/me\x00"), null },
        .{ started(1, "/opt/bin/claude", "a\nb\x00HOME=/me\x00"), null },
        .{ started(1, "/opt/bin/claude", "a\x1b[2Jb\x00HOME=/me\x00"), null },
        // What the kernel gives for a program that is ending, or replaced itself meanwhile.
        .{ &@as([64]u8, @splat(0)), null },
    }) |case| {
        errdefer std.debug.print("from {f}\n", .{std.ascii.hexEscape(case[0], .lower)});
        try testing.expectEqualStrings(case[1] orelse "none", typed_name.parse(case[0]) orelse "none");
    }
}

test "what is cut off before the end of the name gives none" {
    const whole = started(1, "/opt/bin/claude", "claude\x00");
    for (0..whole.len) |len| try testing.expectEqual(null, typed_name.parse(whole[0..len]));
    try testing.expectEqualStrings("claude", typed_name.parse(whole).?);
}

test "a program's name is read however long its arguments are, and only when it fits" {
    // Well over a page of memory.
    const long: [64 * 1024:0]u8 = @splat('x');
    // sleep takes only numbers, so the shell keeps the text.
    var argv = [_:null]?[*:0]const u8{ "typed", "-c", "read _", &long };
    var ends: [2]c_int = undefined;
    try testing.expectEqual(0, c.pipe(&ends));
    defer _ = c.close(ends[1]);
    const pid = c.fork();
    if (pid == 0) {
        _ = c.dup2(ends[0], c.STDIN_FILENO);
        _ = c.close(ends[1]);
        _ = c.execv("/bin/sh", @ptrCast(&argv));
        c._exit(127);
    }
    _ = c.close(ends[0]);
    defer {
        _ = c.kill(pid, c.SIGKILL);
        var status: c_int = 0;
        _ = c.waitpid(pid, &status, 0);
    }
    const tries = 500;
    var out: [256]u8 = undefined;
    for (0..tries) |_| {
        if (typed_name.read(pid, &out)) |name| if (std.mem.eql(u8, name, "typed")) break;
        _ = c.usleep(10 * 1000);
    } else return error.Timeout;
    try testing.expectEqual(null, typed_name.read(pid, out[0 .. "typed".len - 1]));
}

test "a process that is not there or is another user's has no name to read" {
    var out: [256]u8 = undefined;
    // launchd, and a number above every process ID.
    const nobody = 1 << 30;
    for ([_]c.pid_t{ 1, nobody }) |pid| try testing.expectEqual(null, typed_name.read(pid, &out));
}
