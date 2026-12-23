//! The name a program was started by: what was typed for it (claude), where the kernel's name is that of the file that
//! runs (claude.exe).
const std = @import("std");
const c = @import("posix");

/// The name the process was started by, copied into out. null when it cannot be read, as a process of another user's
/// (sudo, top), or does not fit.
pub fn read(pid: c.pid_t, out: []u8) ?[]const u8 {
    var mib = [_]c_int{ c.CTL_KERN, c.KERN_PROCARGS2, pid };
    var len: usize = 0;
    // Into less room than everything takes, the kernel copies only zeros, so ask how much that is.
    if (c.sysctl(&mib, mib.len, null, &len, null, 0) != 0) return null;
    const started = std.heap.c_allocator.alloc(u8, len) catch return null;
    defer std.heap.c_allocator.free(started);
    if (c.sysctl(&mib, mib.len, started.ptr, &len, null, 0) != 0) return null;
    const name = parse(started[0..len]) orelse return null;
    if (name.len > out.len) return null;
    @memcpy(out[0..name.len], name);
    return out[0..name.len];
}

/// Python's own variable, after the end of the string before it.
const python_variable = "\x00__PYVENV_LAUNCHER__=";

/// Finds the name in what KERN_PROCARGS2 gives: the number of arguments, the path that was run, zeros, then the
/// arguments and the environment, each with a zero after it. The first argument is what was typed, which a program can
/// write over: null when that leaves no name.
pub fn parse(started: []const u8) ?[]const u8 {
    if (started.len < @sizeOf(c_int)) return null;
    if (std.mem.readInt(c_int, started[0..@sizeOf(c_int)], .native) < 1) return null;
    const rest = started[@sizeOf(c_int)..];
    const path = rest[0 .. std.mem.indexOfScalar(u8, rest, 0) orelse return null];
    const start = std.mem.indexOfNonePos(u8, rest, path.len, &.{0}) orelse return null;
    var name = rest[start .. std.mem.indexOfScalarPos(u8, rest, start, 0) orelse return null];
    // A program that wrote a title there ("npm run dev", "nginx: master process") starts it with its name. What was typed
    // may have the same characters, and is the end of the path.
    if (!std.mem.endsWith(u8, path, name)) name = name[0 .. std.mem.indexOfAny(u8, name, " :") orelse name.len];
    // With an empty first argument, this is a variable of the environment, which may be a secret.
    if (std.mem.indexOfScalar(u8, name, '=') != null) return null;
    // Python from Homebrew or Xcode replaces python3 with a file named Python, its path in place of what was typed, which
    // is then only in a variable.
    if (std.mem.eql(u8, std.fs.path.basename(name), "Python")) {
        if (std.mem.indexOf(u8, rest, python_variable)) |at| name = std.mem.sliceTo(rest[at + python_variable.len ..], 0);
    }
    name = std.fs.path.basename(name);
    // A login shell is started as "-zsh".
    if (std.mem.startsWith(u8, name, "-")) name = name[1..];
    for (name) |byte| if (std.ascii.isControl(byte)) return null;
    return if (name.len == 0) null else name;
}
