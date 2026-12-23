//! How many files upaa may have open at once. macOS starts an app with 256, which 81 panes use up: each has its
//! terminal and both ends of the pipe that wakes its read thread (#588).
const c = @import("posix");

/// What the programs in the panes get: the limit upaa was started with, since some do work for every file they may open.
pub var started_with: ?c.struct_rlimit = null;

/// Raises the limit to the most that setrlimit takes, unless it is there already.
pub fn raise() void {
    var limit: c.struct_rlimit = undefined;
    if (c.getrlimit(c.RLIMIT_NOFILE, &limit) != 0) return;
    const most: c.rlim_t = @min(c.OPEN_MAX, limit.rlim_max);
    if (limit.rlim_cur == most) return;
    started_with = limit;
    limit.rlim_cur = @max(limit.rlim_cur, most);
    _ = c.setrlimit(c.RLIMIT_NOFILE, &limit);
}

/// Puts back the limit from before raise, in a child of fork: it is only a system call.
pub fn putBack() void {
    if (started_with) |limit| _ = c.setrlimit(c.RLIMIT_NOFILE, &limit);
}
