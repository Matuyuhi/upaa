//! The command that a pane's shell runs, as upaa's zsh and fish startup files (Resources/shell-integration) report it:
//! OSC 7385;run=key;what was typed when it starts, and OSC 7385;end=key;exit code when it ends. The key is the
//! session's own, which only its shell is given, so text that a program prints cannot pass for a report.
const ShellCommand = @This();

const std = @import("std");

key: Key,
/// What was typed for it, as much as fits: typed[0..typed_len].
typed: [typed_max]u8 = undefined,
typed_len: usize = 0,
/// When it started, on the clock that take is given. null while none runs.
started_ms: ?u64 = null,

pub const Key = [key_bytes * 2]u8;
/// How many random bytes a key is made from; it is written in hex.
const key_bytes = 16;
/// The most of what was typed that is kept: the program's name is at its start.
const typed_max = 256;

const run_prefix = "7385;run=";
const end_prefix = "7385;end=";
/// The longest report to keep. What was typed may come cut to it.
pub const sequence_max = run_prefix.len + @sizeOf(Key) + 1 + typed_max;

/// A key no program can guess.
pub fn newKey() Key {
    var bytes: [key_bytes]u8 = undefined;
    std.c.arc4random_buf(&bytes, bytes.len);
    return std.fmt.bytesToHex(bytes, .lower);
}

pub const Report = union(enum) {
    started,
    ended: Ended,
};

/// typed is valid until the next command starts.
pub const Ended = struct { typed: []const u8, code: i32, ran_ms: u64 };

/// Reads an OSC sequence that came at now_ms. null when it is not a report of this shell's, or is an end with no start,
/// as of an empty line in zsh.
pub fn take(self: *ShellCommand, sequence: []const u8, now_ms: u64) ?Report {
    if (self.value(sequence, run_prefix)) |typed| {
        self.typed_len = @min(typed.len, typed_max);
        @memcpy(self.typed[0..self.typed_len], typed[0..self.typed_len]);
        self.started_ms = now_ms;
        return .started;
    }
    const code = std.fmt.parseInt(i32, self.value(sequence, end_prefix) orelse return null, 10) catch return null;
    const started_ms = self.started_ms orelse return null;
    self.started_ms = null;
    return .{ .ended = .{ .typed = self.typed[0..self.typed_len], .code = code, .ran_ms = now_ms -| started_ms } };
}

/// What follows the prefix, the key and a semicolon. null without the prefix or with another key.
pub fn value(self: *const ShellCommand, sequence: []const u8, prefix: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, sequence, prefix)) return null;
    const rest = sequence[prefix.len..];
    if (rest.len <= self.key.len or rest[self.key.len] != ';' or !std.mem.startsWith(u8, rest, &self.key)) return null;
    return rest[self.key.len + 1 ..];
}
