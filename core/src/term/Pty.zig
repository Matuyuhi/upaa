//! PTY and the child process (shell) running on it.
const Pty = @This();

const std = @import("std");
const c = @import("posix");
const typed_name = @import("typed_name.zig");
const version = @import("../version.zig");

/// Parent-side fd. Reads get the child's output; writes become input to the child. Neither waits (O_NONBLOCK).
master: c_int,
child: c.pid_t,
/// Whether the child is a shell that shows itself, at its prompt, what is typed (editsLines), also what came before.
edits_lines: bool = false,

pub const Size = struct {
    cols: u16,
    rows: u16,
    width_px: u16 = 0,
    height_px: u16 = 0,

    fn winsize(size: Size) c.struct_winsize {
        return .{ .ws_col = size.cols, .ws_row = size.rows, .ws_xpixel = size.width_px, .ws_ypixel = size.height_px };
    }
};

pub const SpawnError = error{ ForkFailed, NoShell, OutOfMemory };

/// How many times a terminal is asked for. macOS makes room for 16 at a time and turns one away (ENXIO) when that room was
/// full as it looked and one closed just then; the next try gets that one's place (#527). With as many open as the Mac
/// allows (kern.tty.ptmx_max), it turns away every try.
const open_tries = 10;

/// If command is null, starts the user's login shell as a login shell, in start_dir or else the home directory.
/// If not null, runs /bin/sh -c command in start_dir or else the current directory (for tests and screen dumps).
/// integration_dir is the directory with upaa's startup files for zsh and fish (Resources/shell-integration).
/// A login shell that is one of them is pointed at its files there, as integrationFor says, and finds report_key, which
/// its reports to upaa carry (ShellCommand), in report_key_name. command finds the key there too.
pub fn spawn(command: ?[*:0]const u8, start_dir: ?[*:0]const u8, size: Size, integration_dir: ?[*:0]const u8, report_key: []const u8) SpawnError!Pty {
    // malloc is not allowed between fork and exec, so build the needed strings before fork.
    const path: [*:0]const u8 = if (command == null) loginShell() orelse return error.NoShell else "/bin/sh";
    var argv0_buf: [256]u8 = undefined;
    var argv: [4:null]?[*:0]const u8 = if (command) |cmd|
        .{ "sh", "-c", cmd, null }
    else
        .{ loginArgv0(path, &argv0_buf), null, null, null };
    const dir: ?[*:0]const u8 = start_dir orelse if (command == null) c.getenv("HOME") else null;
    var arena: std.heap.ArenaAllocator = .init(std.heap.c_allocator);
    defer arena.deinit();
    const integration: ?Integration = if (command == null and integration_dir != null)
        try integrationFor(arena.allocator(), path, std.mem.span(integration_dir.?))
    else
        null;
    const env = try childEnv(arena.allocator(), command, integration, report_key);

    // posix_spawn in place of execve, for a flag execve does not have: the child keeps its terminal (0, 1 and 2) and
    // none of this process's other files.
    var attr: c.posix_spawnattr_t = null;
    if (c.posix_spawnattr_init(&attr) != 0) return error.OutOfMemory;
    defer _ = c.posix_spawnattr_destroy(&attr);
    var files: c.posix_spawn_file_actions_t = null;
    if (c.posix_spawn_file_actions_init(&files) != 0) return error.OutOfMemory;
    defer _ = c.posix_spawn_file_actions_destroy(&files);
    if (c.posix_spawnattr_setflags(&attr, c.POSIX_SPAWN_SETEXEC | c.POSIX_SPAWN_CLOEXEC_DEFAULT) != 0) return error.OutOfMemory;
    for ([_]c_int{ c.STDIN_FILENO, c.STDOUT_FILENO, c.STDERR_FILENO }) |fd| {
        if (c.posix_spawn_file_actions_addinherit_np(&files, fd) != 0) return error.OutOfMemory;
    }

    var ws = size.winsize();
    var master: c_int = -1;
    const pid = for (0..open_tries) |_| {
        const pid = c.forkpty(&master, null, null, &ws);
        if (pid >= 0 or std.c._errno().* != c.ENXIO) break pid;
    } else -1;
    if (pid < 0) return error.ForkFailed;
    if (pid == 0) {
        // Child process. From here to exec, call only async-signal-safe functions.
        if (dir) |d| _ = c.chdir(d);
        // With SETEXEC it replaces this process, as execve does, and returns only when it fails. POSIX does not list it
        // as async-signal-safe, but macOS's (xnu libsyscall posix_spawn.c) allocates and locks nothing: it fills a
        // struct on the stack and makes the system call.
        _ = c.posix_spawn(null, path, &files, &attr, @ptrCast(&argv), @ptrCast(env.ptr));
        c._exit(127);
    }
    _ = c.fcntl(master, c.F_SETFL, @as(c_int, c.O_NONBLOCK));
    return .{ .master = master, .child = pid, .edits_lines = command == null and editsLines(std.mem.span(path)) };
}

/// Whether the shell is known to show what is typed itself. Another may leave that to the terminal, as dash does.
pub fn editsLines(shell: []const u8) bool {
    for ([_][]const u8{ "zsh", "fish", "bash" }) |name| {
        if (std.mem.eql(u8, std.fs.path.basename(shell), name)) return true;
    }
    return false;
}

/// The environment variable that points a login shell at upaa's startup files, and its value. The shell's startup
/// files find the user's own value in UPAA_ and the name, unset if the user had none, and put it back.
const Integration = struct { name: []const u8, value: [:0]const u8 };

/// Where the shell's startup files find the user's own value of the integration's variable: this and the name.
const user_value_prefix = "UPAA_";

/// zsh reads ZDOTDIR/.zshenv first. fish loads fish/vendor_conf.d from each directory in XDG_DATA_DIRS, so upaa's goes
/// first, before the user's. Without the user's, it is the only one: fish then adds its own vendor directories, as it
/// does when XDG_DATA_DIRS is unset. null for other shells.
fn integrationFor(arena: std.mem.Allocator, shell: [*:0]const u8, dir: []const u8) error{OutOfMemory}!?Integration {
    const full = std.mem.span(shell);
    const base = if (std.mem.lastIndexOfScalar(u8, full, '/')) |i| full[i + 1 ..] else full;
    if (std.mem.eql(u8, base, "zsh"))
        return .{ .name = "ZDOTDIR", .value = try std.fmt.allocPrintSentinel(arena, "{s}/zsh", .{dir}, 0) };
    if (std.mem.eql(u8, base, "fish")) {
        const old: ?[*:0]const u8 = c.getenv("XDG_DATA_DIRS");
        const value = if (old != null and old.?[0] != 0)
            try std.fmt.allocPrintSentinel(arena, "{s}:{s}", .{ dir, std.mem.span(old.?) }, 0)
        else
            try std.fmt.allocPrintSentinel(arena, "{s}", .{dir}, 0);
        return .{ .name = "XDG_DATA_DIRS", .value = value };
    }
    return null;
}

/// Set in every child in place of this process's values, which may be those of the terminal that started upaa.
const terminal_env = [_][:0]const u8{
    "TERM=xterm-256color",
    "TERM_PROGRAM=upaa",
    "TERM_PROGRAM_VERSION=" ++ version.current,
    "COLORTERM=truecolor",
};

/// Where the shell's startup files find the key for their reports. They take it out, so that no program gets it.
const report_key_name = "UPAA_REPORT_KEY";

/// The child's environment: this process's, with terminal_env set, and with the integration's variable set if it is not
/// null, the old value moved to user_value_prefix and the name. The report key is set too, but not for a login shell
/// without the integration, which would pass it on to every program. Built before fork, because setenv may allocate.
pub fn childEnv(arena: std.mem.Allocator, command: ?[*:0]const u8, integration: ?Integration, report_key: []const u8) error{OutOfMemory}![:null]?[*:0]const u8 {
    const environ: [*:null]?[*:0]const u8 = @ptrCast(c._NSGetEnviron().*);
    const count = std.mem.len(environ);
    // Room for every entry, terminal_env, the report key, the integration's variable and the null at the end.
    const env = try arena.allocSentinel(?[*:0]const u8, count + terminal_env.len + 3, null);
    var n: usize = 0;
    for (environ[0..count]) |entry| {
        const s = std.mem.span(entry.?);
        if (setsTerminalEnv(s) or isVariable(s, report_key_name)) continue;
        if (integration) |i| {
            if (isVariable(s, i.name)) {
                env[n] = (try std.fmt.allocPrintSentinel(arena, "{s}{s}", .{ user_value_prefix, s }, 0)).ptr;
                n += 1;
                continue;
            }
            if (std.mem.startsWith(u8, s, user_value_prefix) and isVariable(s[user_value_prefix.len..], i.name)) continue;
        }
        env[n] = entry;
        n += 1;
    }
    for (terminal_env) |entry| {
        env[n] = entry.ptr;
        n += 1;
    }
    if (command != null or integration != null) {
        env[n] = (try std.fmt.allocPrintSentinel(arena, "{s}={s}", .{ report_key_name, report_key }, 0)).ptr;
        n += 1;
    }
    if (integration) |i| {
        env[n] = (try std.fmt.allocPrintSentinel(arena, "{s}={s}", .{ i.name, i.value }, 0)).ptr;
        n += 1;
    }
    env[n] = null;
    return env[0..n :null];
}

/// Whether the environment entry sets one of terminal_env's variables.
fn setsTerminalEnv(entry: []const u8) bool {
    for (terminal_env) |own| {
        if (isVariable(entry, variableName(own))) return true;
    }
    return false;
}

/// The variable an environment entry sets: what comes before its '='.
fn variableName(entry: []const u8) []const u8 {
    return entry[0 .. std.mem.indexOfScalar(u8, entry, '=') orelse entry.len];
}

/// Whether the environment entry sets the variable.
fn isVariable(entry: []const u8, name: []const u8) bool {
    return entry.len > name.len and entry[name.len] == '=' and std.mem.startsWith(u8, entry, name);
}

pub fn resize(pty: Pty, size: Size) void {
    var ws = size.winsize();
    _ = c.ioctl(pty.master, c.TIOCSWINSZ, &ws);
}

/// Writes as much as there is room for in the child's input, without waiting for more. Returns how many bytes are done
/// with: all of them once the child has exited, since nothing reads them.
pub fn write(pty: Pty, bytes: []const u8) usize {
    var done: usize = 0;
    while (done < bytes.len) {
        const n = c.write(pty.master, bytes.ptr + done, bytes.len - done);
        if (n > 0) {
            done += @intCast(n);
        } else if (n == 0) {
            return done;
        } else switch (std.c._errno().*) {
            c.EINTR => {},
            c.EAGAIN => return done,
            else => return bytes.len,
        }
    }
    return done;
}

/// The child's current directory, read from the kernel, so the shell needs no setup to report it. null if unknown.
pub fn cwd(pty: Pty, out: []u8) ?[]const u8 {
    var info: c.struct_proc_vnodepathinfo = undefined;
    const size: c_int = @sizeOf(c.struct_proc_vnodepathinfo);
    if (c.proc_pidinfo(pty.child, c.PROC_PIDVNODEPATHINFO, 0, &info, size) != size) return null;
    const path = std.mem.sliceTo(&info.pvi_cdir.vip_path, 0);
    if (path.len == 0 or path.len > out.len) return null;
    @memcpy(out[0..path.len], path);
    return out[0..path.len];
}

/// The process group in the terminal's foreground when it is not the shell's: a command the shell started, whose
/// process ID is the group's. null while the shell itself has the terminal.
pub fn foreground(pty: Pty) ?c.pid_t {
    const group = c.tcgetpgrp(pty.master);
    return if (group <= 0 or group == pty.child) null else group;
}

/// Whether the terminal hides what is typed, as while sudo, ssh or su asks for a password: it takes a line at a time
/// (ICANON) without showing it (ECHO). A program that reads each key (a shell's prompt, vim) turns both off.
pub fn hidesInput(pty: Pty) bool {
    var mode: c.struct_termios = undefined;
    return c.tcgetattr(pty.master, &mode) == 0 and mode.c_lflag & c.ICANON != 0 and mode.c_lflag & c.ECHO == 0;
}

/// Whether the terminal itself shows what is typed, as while a shell starts. One that edits lines turns that off at its
/// prompt.
pub fn echoes(pty: Pty) bool {
    var mode: c.struct_termios = undefined;
    return c.tcgetattr(pty.master, &mode) == 0 and mode.c_lflag & c.ECHO != 0;
}

/// Whether the shell waits for a command at its prompt: it has the terminal, and reads each key, as zsh, fish and bash
/// do while a line is typed. Not while it still starts, or runs something that is no program of its own (a builtin, a
/// function). A shell that takes whole lines there (dash) is never known to wait.
pub fn atPrompt(pty: Pty) bool {
    var mode: c.struct_termios = undefined;
    return pty.foreground() == null and c.tcgetattr(pty.master, &mode) == 0 and mode.c_lflag & c.ICANON == 0;
}

/// The name one of the user's processes was started by, or else that of the file it runs, copied into out; "" when
/// neither can be read.
fn processName(pid: c.pid_t, out: []u8) []const u8 {
    return typed_name.read(pid, out) orelse out[0..@intCast(@max(c.proc_name(pid, out.ptr, @intCast(out.len)), 0))];
}

/// The name of the program in the terminal's foreground when it is not the shell (a command the shell started), copied
/// into out; "" when its name cannot be read. null while the shell itself has the terminal.
pub fn running(pty: Pty, out: []u8) ?[]const u8 {
    const group = pty.foreground() orelse return null;
    const own = processName(group, out);
    if (own.len > 0) return own;
    // processName reads only the user's own processes, and a setuid program (top, sudo) runs as root. The kernel's
    // process table, which ps reads, gives any process's name, cut to 16 bytes.
    var mib = [_]c_int{ c.CTL_KERN, c.KERN_PROC, c.KERN_PROC_PID, group };
    var info: c.struct_kinfo_proc = undefined;
    var size: usize = @sizeOf(c.struct_kinfo_proc);
    if (c.sysctl(&mib, mib.len, &info, &size, null, 0) != 0 or size == 0) return out[0..0];
    const name = std.mem.sliceTo(&info.kp_proc.p_comm, 0);
    const len = @min(name.len, out.len);
    @memcpy(out[0..len], name[0..len]);
    return out[0..len];
}

/// Whether the process is the shell's child and has not ended (one that ended and waits to be reaped has), as a
/// process of the shell's jobs is until it ends. Another process that takes its pid after that is not the shell's.
pub fn job(pty: Pty, pid: c.pid_t) bool {
    var mib = [_]c_int{ c.CTL_KERN, c.KERN_PROC, c.KERN_PROC_PID, pid };
    var info: c.struct_kinfo_proc = undefined;
    var size: usize = @sizeOf(c.struct_kinfo_proc);
    if (c.sysctl(&mib, mib.len, &info, &size, null, 0) != 0 or size == 0) return false;
    return info.kp_eproc.e_ppid == pty.child and info.kp_proc.p_stat != c.SZOMB;
}

/// The names of the programs on the terminal other than the shell (the one in the foreground, and jobs in the
/// background or stopped), as Terminal counts them before it closes a window, leaving out gitstatusd, which themes such
/// as powerlevel10k keep running beside the shell. Each name is followed by '\n', and is empty when it cannot be read;
/// names that do not fit in out are left out. Returns the length written.
pub fn programs(pty: Pty, out: []u8) usize {
    const size = @sizeOf(c.struct_kinfo_proc);
    var shell: c.struct_kinfo_proc = undefined;
    var len: usize = size;
    var mib = [4]c_int{ c.CTL_KERN, c.KERN_PROC, c.KERN_PROC_PID, pty.child };
    if (c.sysctl(&mib, mib.len, &shell, &len, null, 0) != 0 or len != size) return 0;
    mib[2] = c.KERN_PROC_TTY;
    mib[3] = shell.kp_eproc.e_tdev;
    if (c.sysctl(&mib, mib.len, null, &len, null, 0) != 0) return 0;
    // Room for a few more, since programs may start between the two calls.
    const procs = std.heap.c_allocator.alloc(c.struct_kinfo_proc, len / size + 8) catch return 0;
    defer std.heap.c_allocator.free(procs);
    len = procs.len * size;
    if (c.sysctl(&mib, mib.len, procs.ptr, &len, null, 0) != 0) return 0;

    var n: usize = 0;
    for (procs[0 .. len / size]) |proc| {
        const pid = proc.kp_proc.p_pid;
        if (pid == pty.child or proc.kp_proc.p_stat == c.SZOMB) continue;
        var buf: [256]u8 = undefined;
        const name = processName(pid, &buf);
        if (std.mem.startsWith(u8, name, "gitstatusd")) continue;
        if (n + name.len + 1 > out.len) break;
        @memcpy(out[n..][0..name.len], name);
        out[n + name.len] = '\n';
        n += name.len + 1;
    }
    return n;
}

/// How long the child has to end after the hangup before it is killed, at least (a shell may write its history first),
/// and how often it is looked at meanwhile.
const hangup_grace_ms = 10_000;
const hangup_poll_ms = 50;

/// Hangs up the child and closes the fd. The child is reaped on a thread of its own, so the caller (the app's main
/// thread) does not wait for it: a shell was seen to keep running after the hangup (#164).
pub fn deinit(pty: Pty) void {
    _ = c.kill(pty.child, c.SIGHUP);
    _ = c.close(pty.master);
    const thread = std.Thread.spawn(.{}, reap, .{pty.child}) catch return reap(pty.child);
    thread.detach();
}

/// Waits for the child, and kills it if it is still running after hangup_grace_ms.
fn reap(child: c.pid_t) void {
    var status: c_int = 0;
    var waited: u32 = 0;
    while (c.waitpid(child, &status, c.WNOHANG) == 0) : (waited += hangup_poll_ms) {
        if (waited >= hangup_grace_ms) {
            _ = c.kill(child, c.SIGKILL);
            _ = c.waitpid(child, &status, 0);
            return;
        }
        _ = c.usleep(hangup_poll_ms * 1000);
    }
}

fn loginShell() ?[*:0]const u8 {
    if (c.getpwuid(c.getuid())) |pw| {
        if (pw.*.pw_shell) |shell| {
            if (shell[0] != 0) return shell;
        }
    }
    return c.getenv("SHELL");
}

/// Sets argv[0] to the "-zsh" form, following the convention for starting a login shell.
fn loginArgv0(path: [*:0]const u8, buf: []u8) [*:0]const u8 {
    const full = std.mem.span(path);
    const base = if (std.mem.lastIndexOfScalar(u8, full, '/')) |i| full[i + 1 ..] else full;
    if (base.len + 2 > buf.len) return path;
    buf[0] = '-';
    @memcpy(buf[1..][0..base.len], base);
    buf[1 + base.len] = 0;
    return @ptrCast(buf.ptr);
}

test "a line typed unseen, as a password is, is told from one shown and from keys read one by one" {
    const pty = try spawn("read shown; stty -echo; read hidden; stty -icanon; read keys", null, .{ .cols = 80, .rows = 24 }, null, "");
    defer pty.deinit();
    try std.testing.expect(!pty.hidesInput());
    for ([_]bool{ true, false }) |hides| {
        try std.testing.expectEqual(@as(usize, 1), pty.write("\n"));
        var tries: usize = 0;
        while (pty.hidesInput() != hides and tries < 50) : (tries += 1) _ = c.usleep(100 * 1000);
        try std.testing.expectEqual(hides, pty.hidesInput());
    }
}

test "login argv0" {
    var buf: [256]u8 = undefined;
    try std.testing.expectEqualStrings("-zsh", std.mem.span(loginArgv0("/bin/zsh", &buf)));
}

test "the child's environment sets terminal_env and ZDOTDIR once each, over this process's values" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // As when upaa is started from another terminal. Copied, as setenv may free the old string.
    const old: ?[:0]u8 = if (c.getenv("TERM_PROGRAM")) |o|
        try std.fmt.allocPrintSentinel(arena.allocator(), "{s}", .{std.mem.span(o)}, 0)
    else
        null;
    _ = c.setenv("TERM_PROGRAM", "iTerm.app", 1);
    defer _ = if (old) |o| c.setenv("TERM_PROGRAM", o.ptr, 1) else c.unsetenv("TERM_PROGRAM");
    var seen: [terminal_env.len]usize = @splat(0);
    var zdotdirs: usize = 0;
    for (try childEnv(arena.allocator(), null, .{ .name = "ZDOTDIR", .value = "/upaa/zsh" }, "")) |entry| {
        const s = std.mem.span(entry.?);
        for (terminal_env, &seen) |own, *count| {
            if (isVariable(s, variableName(own))) {
                try std.testing.expectEqualStrings(own, s);
                count.* += 1;
            }
        }
        if (std.mem.startsWith(u8, s, "ZDOTDIR=")) {
            try std.testing.expectEqualStrings("ZDOTDIR=/upaa/zsh", s);
            zdotdirs += 1;
        }
    }
    for (seen) |count| try std.testing.expectEqual(@as(usize, 1), count);
    try std.testing.expectEqual(@as(usize, 1), zdotdirs);
}

test "fish is pointed at upaa's directory before the user's data directories, which it can put back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Copied, as setenv may free the old string.
    const old: ?[:0]u8 = if (c.getenv("XDG_DATA_DIRS")) |o|
        try std.fmt.allocPrintSentinel(arena.allocator(), "{s}", .{std.mem.span(o)}, 0)
    else
        null;
    defer _ = if (old) |o| c.setenv("XDG_DATA_DIRS", o.ptr, 1) else c.unsetenv("XDG_DATA_DIRS");

    _ = c.unsetenv("XDG_DATA_DIRS");
    const fish = (try integrationFor(arena.allocator(), "/opt/homebrew/bin/fish", "/upaa")).?;
    try std.testing.expectEqualStrings("/upaa", fish.value);

    _ = c.setenv("XDG_DATA_DIRS", "/mine", 1);
    const env = try childEnv(arena.allocator(), null, (try integrationFor(arena.allocator(), "fish", "/upaa")).?, "");
    var found: usize = 0;
    for (env) |entry| {
        const s = std.mem.span(entry.?);
        if (std.mem.eql(u8, s, "XDG_DATA_DIRS=/upaa:/mine") or std.mem.eql(u8, s, "UPAA_XDG_DATA_DIRS=/mine")) found += 1;
        try std.testing.expect(!std.mem.startsWith(u8, s, "XDG_DATA_DIRS=/mine"));
    }
    try std.testing.expectEqual(@as(usize, 2), found);
}
