//! What goes to the program: keys, pastes and the terminal's answers. It is written at once while the program reads its
//! input, and waits here for room when it does not, so that no thread waits for the program.
const Outbox = @This();

const std = @import("std");
const Pty = @import("Pty.zig");

const alloc = std.heap.c_allocator;

mutex: std.c.pthread_mutex_t = .{},
/// What waits is bytes[done..].
bytes: std.ArrayList(u8) = .empty,
done: usize = 0,

pub fn deinit(self: *Outbox) void {
    self.bytes.deinit(alloc);
}

/// Sends text after what waits already. Returns whether flush has to be called once there is room: something waits now,
/// and nothing did before. With more than limit bytes waiting, the text is dropped.
pub fn send(self: *Outbox, pty: Pty, text: []const u8, limit: usize) bool {
    self.lock();
    defer self.unlock();
    const before = self.bytes.items.len - self.done;
    if (before > limit) return false;
    const rest = if (before == 0) text[pty.write(text)..] else text;
    if (rest.len == 0) return false;
    self.bytes.appendSlice(alloc, rest) catch return false;
    return before == 0;
}

/// Writes what there is room for now.
pub fn flush(self: *Outbox, pty: Pty) void {
    self.lock();
    defer self.unlock();
    self.done += pty.write(self.bytes.items[self.done..]);
    // What waits moves to the front once it is the smaller part, so that the list does not keep what is sent.
    const rest = self.bytes.items[self.done..];
    if (rest.len > self.done) return;
    @memmove(self.bytes.items[0..rest.len], rest);
    self.bytes.shrinkRetainingCapacity(rest.len);
    self.done = 0;
    if (rest.len == 0) self.bytes.clearAndFree(alloc);
}

/// How many bytes wait.
pub fn waiting(self: *Outbox) usize {
    self.lock();
    defer self.unlock();
    return self.bytes.items.len - self.done;
}

fn lock(self: *Outbox) void {
    _ = std.c.pthread_mutex_lock(&self.mutex);
}

fn unlock(self: *Outbox) void {
    _ = std.c.pthread_mutex_unlock(&self.mutex);
}
