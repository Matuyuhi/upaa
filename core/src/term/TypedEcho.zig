//! A line typed for the user, such as `claude --resume` in a tab from last time, into a shell that is still starting. The
//! terminal shows what it gets then (ECHO), and the shell shows the line again at its prompt, so the terminal's is taken
//! out of the output (#483). A startup file that reads a line (read) takes it unseen. Typing it only at the prompt instead
//! would need a limit for a prompt that never comes, and would have a question that a startup file asks take the line for
//! its answer.
const TypedEcho = @This();

const std = @import("std");

const alloc = std.heap.c_allocator;

/// The line as the terminal shows it, until it comes; empty when none is to come.
shown: []u8 = &.{},

pub fn deinit(self: *TypedEcho) void {
    alloc.free(self.shown);
    self.shown = &.{};
}

/// The line, with the Return that ends it, or several, are about to go to a terminal that shows them.
pub fn expect(self: *TypedEcho, line: []const u8) void {
    self.deinit();
    const ends = std.mem.replaceOwned(u8, alloc, line, "\r", "\n") catch return;
    defer alloc.free(ends);
    self.shown = std.mem.replaceOwned(u8, alloc, ends, "\n", "\r\n") catch &.{};
}

/// Takes the line out of the output, and returns what is left of it. Once the terminal no longer shows what it gets
/// (echoes), only the shell shows the line, which stays.
pub fn takeFrom(self: *TypedEcho, output: []u8, echoes: bool) []u8 {
    // The terminal shows a line in one go, so it is not cut by the end of the output.
    const start = std.mem.indexOf(u8, output, self.shown) orelse {
        if (!echoes) self.deinit();
        return output;
    };
    const rest = output[start + self.shown.len ..];
    @memmove(output[start..][0..rest.len], rest);
    self.deinit();
    return output[0 .. start + rest.len];
}
