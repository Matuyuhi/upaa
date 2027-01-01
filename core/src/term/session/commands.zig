//! What upaa's zsh and fish startup files tell a Session: the shell's jobs, and the command it runs.
const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const ShellCommand = @import("../ShellCommand.zig");
const clock = @import("../../clock.zig");
const outputStarted = @import("output.zig").outputStarted;
const outputEnded = @import("output.zig").outputEnded;

/// The most processes of the shell's jobs that upaa follows. A shell with more counts as one that does not report.
pub const max_job_pids = 32;
const jobs_prefix = "7385;jobs=";
/// The most digits of a process ID on macOS (its PID_MAX is 99999).
const pid_digits = 5;
/// The longest report of jobs, with the shell's key, room for max_job_pids process IDs and their commas. One that is
/// longer than the terminal keeps comes cut, and counts as no report.
pub const jobs_sequence_max = jobs_prefix.len + @sizeOf(ShellCommand.Key) + 1 + max_job_pids * (pid_digits + 1);

/// Takes the process IDs of the jobs (OSC 7385;jobs=key;pid,pid,...) and what the shell runs (ShellCommand) from upaa's
/// zsh and fish startup files, and ignores any other sequence, as one without the shell's key. Called from inside
/// ghostty_terminal_vt_write, so the mutex is already held.
pub fn onUnknownSequence(_: vt.GhosttyTerminal, userdata: ?*anyopaque, sequence: [*c]const vt.GhosttyTerminalUnknownSequence) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (sequence.*.tag != vt.GHOSTTY_TERMINAL_UNKNOWN_SEQUENCE_OSC) return;
    const osc = sequence.*.value.osc;
    if (osc.content.len == 0) return;
    const content = osc.content.ptr[0..osc.content.len];
    if (self.command.value(content, jobs_prefix)) |list| {
        self.job_count = if (osc.truncated) -1 else parseJobs(list, &self.job_pids);
        return;
    }
    const report = self.command.take(content, clock.nowMs()) orelse return;
    switch (report) {
        // Without a text, nothing ran: a line that the shell could not read. The output before it stays.
        .started => if (self.command.typed_len > 0) outputStarted(self),
        .ended => |end| if (end.typed.len > 0) outputEnded(self, end.code),
    }
    const tell = self.callbacks.on_command orelse return;
    switch (report) {
        .started => tell(self.callbacks.userdata, null, 0, 0, 0),
        .ended => |end| tell(self.callbacks.userdata, end.typed.ptr, end.typed.len, end.code, end.ran_ms),
    }
}

/// The agent that the shell's ssh asks for keys, as the startup files reported it before the last command (#806), copied into
/// out. Returns its length, 0 without one or when it does not fit.
pub fn sshAgent(self: *Session, out: []u8) usize {
    self.lock();
    defer self.unlock();
    const agent = self.command.agent[0..self.command.agent_len];
    if (agent.len > out.len) return 0;
    @memcpy(out[0..agent.len], agent);
    return agent.len;
}

/// Writes the process IDs in a list separated by commas into pids, leaving out 0, which fish gives a job's functions
/// and builtins. Returns how many, or -1 for "-1", which the startup files send while a command runs, and for a list
/// that does not parse or fit.
pub fn parseJobs(list: []const u8, pids: []c.pid_t) i32 {
    if (std.mem.eql(u8, list, "-1")) return -1;
    var n: usize = 0;
    var fields = std.mem.tokenizeScalar(u8, list, ',');
    while (fields.next()) |field| {
        const pid = std.fmt.parseInt(c.pid_t, field, 10) catch return -1;
        if (pid <= 0) continue;
        if (n == pids.len) return -1;
        pids[n] = pid;
        n += 1;
    }
    return @intCast(n);
}
