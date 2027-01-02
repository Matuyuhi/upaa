//! A session whose program prints nothing: the tests feed the terminal what zsh, with upaa's startup files, and its commands
//! would.
const std = @import("std");
const Session = @import("core").Session;
const testing = std.testing;

pub const cols = 20;
pub const rows = 6;

pub fn create() !*Session {
    return Session.create(.{ .size = .{ .cols = cols, .rows = rows }, .command = "read _" });
}

/// A marked prompt, and a command that starts at it, as zsh sends them.
pub fn start(self: *Session, typed: []const u8) void {
    startAt(self, "$ ", typed);
}

/// The same with a prompt of its own.
pub fn startAt(self: *Session, prompt: []const u8, typed: []const u8) void {
    var buf: [1024]u8 = undefined;
    self.feed(std.fmt.bufPrint(&buf, "\x1b]7385;jobs={s};\x07", .{&self.command.key}) catch unreachable);
    self.feed(std.fmt.bufPrint(&buf, "\x1b]133;A\x07{s}\x1b]133;B\x07x\r\n", .{prompt}) catch unreachable);
    self.feed(std.fmt.bufPrint(&buf, "\x1b]7385;jobs={s};-1\x07\x1b]7385;run={s};{s}\x07\x1b]133;C\x07", .{
        &self.command.key, &self.command.key, typed,
    }) catch unreachable);
}

pub fn end(self: *Session, code: i32) void {
    var buf: [128]u8 = undefined;
    self.feed(std.fmt.bufPrint(&buf, "\x1b]7385;end={s};{d}\x07", .{ &self.command.key, code }) catch unreachable);
}

/// A command that prints printed, and the next prompt.
pub fn run(self: *Session, printed: []const u8) void {
    start(self, "x");
    self.feed(printed);
    end(self, 0);
    self.feed("$ ");
}

/// Expects this text of the last output.
pub fn expectText(self: *Session, expected: []const u8) !void {
    try expectTextOf(self, self.lastOutput(), expected);
}

/// Expects this text of what the command that runs has printed.
pub fn expectTextSoFar(self: *Session, expected: []const u8) !void {
    try expectTextOf(self, self.outputSoFar(), expected);
}

fn expectTextOf(self: *Session, found: ?Session.Output, expected: []const u8) !void {
    const output = found orelse return error.NoOutput;
    var out: [1024]u8 = undefined;
    const n = self.outputText(output.id, &out);
    try testing.expectEqualStrings(expected, std.mem.trim(u8, out[0..@min(n, out.len)], "\n"));
}
