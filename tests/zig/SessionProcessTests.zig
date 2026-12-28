//! The program a session starts, and the processes under it.
const std = @import("std");
const c = @import("posix");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const waitForPrograms = @import("waitForPrograms.zig").waitForPrograms;
const parseJobs = Session.parseJobs;

test "shell output reaches the terminal" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();

    // Wait for the shell to compute the result so it can be told apart from input echo.
    self.write("echo upaa-$((40+2))\n");
    var out: [4096]u8 = undefined;
    try waitForText(self, "upaa-42", &out);
    try std.testing.expect(self.takeDirty());
}

test "the shell starts in the given directory, and its current directory can be read back" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "pwd; cd /bin && echo moved; read _", .cwd = "/usr" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "moved", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "/usr") != null);
    var buf: [1024]u8 = undefined;
    try std.testing.expectEqualStrings("/bin", buf[0..self.cwd(&buf)]);
}

test "the child gets its terminal and none of this process's other files (#387)" {
    // Well above the numbers the shell gives its own files.
    const extra = 100;
    try std.testing.expectEqual(extra, c.dup2(c.STDERR_FILENO, extra));
    defer _ = c.close(extra);
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = std.fmt.comptimePrint("test -t 0 && test -t 1 && test -t 2 && echo terminal; test -e /dev/fd/{d} || echo closed; echo checked; read _", .{extra}),
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "checked", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "terminal\nclosed\nchecked") != null);
}

test "resize is visible to the child" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();

    self.resize(.{ .cols = 100, .rows = 30 }, 8, 16);
    self.write("stty size\n");
    var out: [4096]u8 = undefined;
    try waitForText(self, "30 100", &out);
}

test "closing does not wait for a child that ignores the hangup (#164)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "trap '' HUP; echo ready; while :; do sleep 1; done" });
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);
    // The test ends before the child's grace, so it ends the child itself.
    const child = self.pty.child;
    defer _ = c.kill(child, c.SIGKILL);
    var start: std.c.timespec = undefined;
    var end: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.MONOTONIC, &start);
    self.destroy();
    _ = std.c.clock_gettime(.MONOTONIC, &end);
    // Far below the child's grace, with room for a loaded machine.
    try std.testing.expect(end.sec - start.sec < 2);
}

test "a program the shell runs in the foreground is told from the shell" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    self.write("sleep 5\n");
    var name: [64]u8 = undefined;
    var n: isize = -1;
    var tries: usize = 0;
    while (tries < 50) : (tries += 1) {
        n = self.running(&name);
        if (n > 0 and std.mem.eql(u8, name[0..@intCast(n)], "sleep")) break;
        _ = c.usleep(100 * 1000);
    }
    try std.testing.expectEqualStrings("sleep", name[0..@intCast(@max(n, 0))]);
}

test "a program is named as it was typed, not after the file that runs (#443)" {
    var folder = std.testing.tmpDir(.{});
    defer folder.cleanup();
    // As npm installs Claude Code: claude is a link to a file named claude.exe.
    try folder.dir.symLink(std.testing.io, "/bin/sleep", "typed", .{});
    const path = try folder.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(path);
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "PATH=$PATH:$PWD exec /bin/sh", .cwd = path });
    defer self.destroy();
    // The last one is a job in the background.
    for ([_][]const u8{ "typed 60\n", "./typed 60\n", "\"$PWD/typed\" 60\n", "typed 60 &\n" }) |line| {
        self.write(line);
        try waitForPrograms(self, "typed\n");
        self.write("\x03kill $!\n");
        try waitForPrograms(self, "");
    }
}

test "python3 is named as it was typed, though it replaces itself with a file named Python (#443)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    // The answer shows once Python itself runs.
    self.write("python3 -c 'print(\"upaa\", 40 + 2); input()'\n");
    var out: [4096]u8 = undefined;
    try waitForText(self, "upaa 42", &out);
    try waitForPrograms(self, "python3\n");
}

test "a shell at its prompt is told from one that starts, runs a builtin or runs a program (#405)" {
    // The sh, until Enter, stands for a slow startup file: no program of its own in the foreground, and no prompt yet.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "sh -c 'read _'; exec /bin/bash" });
    defer self.destroy();
    try std.testing.expect(!self.pty.atPrompt());
    // What is typed, whether the shell is at its prompt after it, and the program that runs then. The shell leaves its prompt
    // before that program runs, and a Control-C sent in between does not reach it (#768).
    for ([_]struct { []const u8, bool, []const u8 }{
        .{ "\n", true, "" }, .{ "read line\n", false, "" }, .{ "\n", true, "" }, .{ "sleep 60\n", false, "sleep\n" }, .{ "\x03", true, "" },
    }) |step| {
        self.write(step[0]);
        try waitForPrograms(self, step[2]);
        var tries: usize = 0;
        while (self.pty.atPrompt() != step[1] and tries < 50) : (tries += 1) _ = c.usleep(100 * 1000);
        try std.testing.expectEqual(step[1], self.pty.atPrompt());
    }
}

test "a job the shell runs in the background is counted among its programs" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    self.write("sleep 5 &\n");
    try waitForPrograms(self, "sleep\n");
}

test "the jobs reported with the shell's key stand for them while their processes run" {
    // The last one, launchd, is no child of the shell, as a process that takes the pid of a job that ended is not. The
    // lists after it have no key, or another.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "sleep 5 & a=$!; sleep 0 & printf '\\033]7385;jobs=%s;%s,%s,1\\007' \"$UPAA_REPORT_KEY\" $a $!; " ++
            "printf '\\033]7385;jobs=\\007\\033]7385;jobs=-1\\007\\033]7385;jobs=%032d;\\007reports-sent' 0; read _",
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "reports-sent", &out);
    try waitForPrograms(self, "\n");
}

test "the jobs the shell reports are read, and a list that does not parse or fit counts as no report" {
    var pids: [2]c.pid_t = undefined;
    try std.testing.expectEqual(@as(i32, 0), parseJobs("", &pids));
    try std.testing.expectEqual(@as(i32, -1), parseJobs("-1", &pids));
    try std.testing.expectEqual(@as(i32, 2), parseJobs("12,0,34", &pids));
    try std.testing.expectEqualSlices(c.pid_t, &.{ 12, 34 }, &pids);
    try std.testing.expectEqual(@as(i32, -1), parseJobs("12,34,56", &pids));
    try std.testing.expectEqual(@as(i32, -1), parseJobs("12,x", &pids));
}
