//! What a pane's shell is started with.
const std = @import("std");
const Pty = @import("core").Pty;

test "a login shell without upaa's startup files, which would not take the key for reports out, is not given it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for ([_]struct { command: ?[*:0]const u8, has_files: bool, given: bool }{
        .{ .command = null, .has_files = false, .given = false },
        .{ .command = null, .has_files = true, .given = true },
        .{ .command = "exit", .has_files = false, .given = true },
    }) |case| {
        const env = try Pty.childEnv(arena.allocator(), case.command, if (case.has_files) .{ .name = "ZDOTDIR", .value = "/upaa/zsh" } else null, "the key");
        var given = false;
        for (env) |entry| given = given or std.mem.eql(u8, std.mem.span(entry.?), "UPAA_REPORT_KEY=the key");
        try std.testing.expectEqual(case.given, given);
    }
}

test "only a shell known to show what is typed itself is taken for one, wherever it is installed" {
    for ([_][]const u8{ "/bin/zsh", "/opt/homebrew/bin/fish", "bash" }) |shell| try std.testing.expect(Pty.editsLines(shell));
    for ([_][]const u8{ "/bin/dash", "/bin/ksh", "/opt/zsh/bin/other", "" }) |shell| try std.testing.expect(!Pty.editsLines(shell));
}

test "a terminal opens while others are closing (#527)" {
    const Churn = struct {
        const threads = 4;
        const opened_by_each = 500;

        fn run(failed: *std.atomic.Value(u32)) void {
            for (0..opened_by_each) |_| {
                const pty = Pty.spawn("exit", null, .{ .cols = 80, .rows = 24 }, null, "") catch |err| {
                    std.debug.print("{t}, errno {d}\n", .{ err, std.c._errno().* });
                    _ = failed.fetchAdd(1, .monotonic);
                    continue;
                };
                pty.deinit();
            }
        }
    };
    var failed: std.atomic.Value(u32) = .init(0);
    var threads: [Churn.threads]std.Thread = undefined;
    for (&threads) |*thread| thread.* = try std.Thread.spawn(.{}, Churn.run, .{&failed});
    for (threads) |thread| thread.join();
    try std.testing.expectEqual(0, failed.load(.monotonic));
}
