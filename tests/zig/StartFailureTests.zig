//! What the app is told when a pane cannot start (upaa_session_new).
const std = @import("std");
const c = @import("posix");
const file_limit = @import("core").file_limit;
const header = @import("upaa_core");

fn openTerminal() c_int {
    return c.posix_openpt(c.O_RDWR | c.O_NOCTTY);
}

fn openFile() c_int {
    return c.open("/dev/null", c.O_RDONLY);
}

test "no terminals left on the Mac is told from no more files for upaa (#586)" {
    var before: c.struct_rlimit = undefined;
    try std.testing.expectEqual(@as(c_int, 0), c.getrlimit(c.RLIMIT_NOFILE, &before));
    defer {
        _ = c.setrlimit(c.RLIMIT_NOFILE, &before);
        // Or the programs of every later test get the last of these limits.
        file_limit.started_with = null;
    }

    // More than the terminals that macOS can be set to allow (999).
    const most = 1024;
    const few = 64;
    for ([_]struct { open: *const fn () c_int, files: c.rlim_t, failure: u8 }{
        .{ .open = openTerminal, .files = most, .failure = header.UPAA_START_NO_TERMINALS },
        .{ .open = openFile, .files = few, .failure = header.UPAA_START_TOO_MANY_FILES },
    }) |case| {
        try std.testing.expectEqual(@as(c_int, 0), c.setrlimit(c.RLIMIT_NOFILE, &.{ .rlim_cur = case.files, .rlim_max = before.rlim_max }));
        var held: [most]c_int = undefined;
        var count: usize = 0;
        defer for (held[0..count]) |fd| {
            _ = c.close(fd);
        };
        var failure: u8 = header.UPAA_START_OTHER;
        // Until none starts: a shell of an earlier test may still end and leave its terminal.
        while (true) {
            while (count < most) : (count += 1) {
                held[count] = case.open();
                if (held[count] < 0) break;
            }
            const session = header.upaa_session_new(80, 24, "exec cat", null, null, null, 0, null, &failure) orelse break;
            header.upaa_session_free(session);
        }
        try std.testing.expectEqual(case.failure, failure);
    }
}
