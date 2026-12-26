//! What the shell's last command printed, for a Claude Code beside it (#702). Only with zsh and fish, whose startup files
//! report where each command starts and ends (commands.zig).
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Output = @import("../Output.zig").Output;
const text = @import("text.zig");

/// A command starts at the cursor. The caller holds the lock, as for outputEnded.
pub fn outputStarted(self: *Session) void {
    const output = &self.output;
    const at = cursor(self);
    output.ended = false;
    output.started = mark(self, &output.start, text.activePoint(at.x, at.y));
    output.rows_above = at.y;
    output.has_prompt = false;
    if (at.y == 0) return;
    const over = text.activePoint(0, at.y - 1);
    output.has_prompt = isTyped(self, over) and mark(self, &output.prompt, over);
}

/// The terminal is about to get another size, and then has it. The marks move with their rows, but how many rows are over the
/// output changes. The caller holds the lock.
pub fn outputResizing(self: *Session) void {
    if (self.output.started and onPrimaryScreen(self)) findClearedStart(self);
}

pub fn outputResized(self: *Session) void {
    if (!self.output.started or !onPrimaryScreen(self)) return;
    const start = placeFrom(vt.GHOSTTY_POINT_TAG_ACTIVE, self.output.start);
    self.output.rows_above = if (start) |at| @intCast(at.y) else 0;
}

/// It ended at the cursor. A program that was killed on the alternate screen leaves it there, with nothing to mark.
pub fn outputEnded(self: *Session, code: i32) void {
    const output = &self.output;
    if (!output.started) return;
    findClearedStart(self);
    const at = cursor(self);
    // At the row's end, the cursor stays on the last character until the next one.
    const on_last = self.get(bool, vt.GHOSTTY_TERMINAL_DATA_CURSOR_PENDING_WRAP);
    output.end_inside_row = at.x > 0;
    output.ended = mark(self, &output.end, text.activePoint(if (on_last) at.x else at.x -| 1, at.y));
    output.started = false;
    output.code = code;
    output.id += 1;
}

/// Moves the start's mark up when the command cleared the screen, as in "clear && ls", which leaves the mark where it was but
/// erases the prompt over it. Then the output starts at what was the top of the screen, or under an older prompt that is
/// still there. Not later than at the end or before a new size: the count of rows is right only until then.
fn findClearedStart(self: *Session) void {
    const output = &self.output;
    if (!output.has_prompt) return;
    const prompt = place(output.prompt) orelse return;
    if (isTyped(self, screenPoint(prompt))) return;
    var first = (place(output.start) orelse return).y;
    var above = output.rows_above;
    while (above > 0 and first > 0 and !isTyped(self, screenPoint(.{ .x = 0, .y = first - 1 }))) : (above -= 1) first -= 1;
    _ = mark(self, &output.start, screenPoint(.{ .x = 0, .y = first }));
    output.has_prompt = false;
}

/// The last command's output, null while one runs, after one that printed nothing, and once the screen was cleared.
pub fn lastOutput(self: *Session) ?Output {
    self.lock();
    defer self.unlock();
    const range = outputRange(self) orelse return null;
    const view = self.get(vt.GhosttyTerminalScrollbar, vt.GHOSTTY_TERMINAL_DATA_SCROLLBAR);
    const rows = range.last.y - range.first.y + 1;
    return .{
        .id = self.output.id,
        .top = @as(i64, range.first.y) - @as(i64, @intCast(view.offset)),
        .rows = rows,
        .code = self.output.code,
        .cut = range.cut or rows > text.history_rows,
        .typed_cut = self.command.typedIsCut(),
    };
}

/// The text of the output with this id, with wrapped lines joined, written to out: of a long one, the last history_rows
/// rows. Returns the full length, 0 when the last output is another by now.
pub fn outputText(self: *Session, id: u64, out: []u8) usize {
    // Reading the scrollback undoes its compression.
    defer self.wake(Session.wake_read);
    self.lock();
    defer self.unlock();
    if (self.output.id != id) return 0;
    const range = outputRange(self) orelse return 0;
    var first = range.first;
    if (range.last.y - first.y >= text.history_rows) first = .{ .x = 0, .y = range.last.y + 1 - text.history_rows };
    var selection = std.mem.zeroes(vt.GhosttySelection);
    if (vt.ghostty_terminal_grid_ref(self.terminal, screenPoint(first), &selection.start) != vt.GHOSTTY_SUCCESS) return 0;
    if (vt.ghostty_terminal_grid_ref(self.terminal, screenPoint(range.last), &selection.end) != vt.GHOSTTY_SUCCESS) return 0;
    return self.format(&selection, out, .joined) orelse 0;
}

/// What was typed for the command whose output has this id, or its start, written to out. Returns the full length.
pub fn outputCommand(self: *Session, id: u64, out: []u8) usize {
    self.lock();
    defer self.unlock();
    if (self.output.id != id or !self.output.ended) return 0;
    const typed = self.command.typed[0..self.command.typed_len];
    const n = @min(typed.len, out.len);
    @memcpy(out[0..n], typed[0..n]);
    return typed.len;
}

const Range = struct { first: vt.GhosttyPointCoordinate, last: vt.GhosttyPointCoordinate, cut: bool };

/// From the first cell of the last output to its last one, counted from the top of the scrollback. null without one. The
/// caller holds the lock.
fn outputRange(self: *Session) ?Range {
    const output = &self.output;
    if (!output.ended or !onPrimaryScreen(self)) return null;
    const end = place(output.end) orelse return null;
    const start = place(output.start);
    const first: vt.GhosttyPointCoordinate = start orelse .{ .x = 0, .y = 0 };
    if (isAfter(first, end)) return null;
    if (output.end_inside_row) return .{ .first = first, .last = end, .cut = start == null };
    if (end.y == first.y) return null;
    const last_column = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS) - 1;
    return .{ .first = first, .last = .{ .x = last_column, .y = end.y - 1 }, .cut = start == null };
}

fn isAfter(one: vt.GhosttyPointCoordinate, other: vt.GhosttyPointCoordinate) bool {
    return one.y > other.y or (one.y == other.y and one.x > other.x);
}

/// Whether the cell is a prompt's or of the line typed after it, by the shell's marks (OSC 133), and not a command's output.
fn isTyped(self: *Session, point: vt.GhosttyPoint) bool {
    var ref = std.mem.zeroes(vt.GhosttyGridRef);
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return false;
    var cell: vt.GhosttyCell = undefined;
    if (vt.ghostty_grid_ref_cell(&ref, &cell) != vt.GHOSTTY_SUCCESS) return false;
    var content: vt.GhosttyCellSemanticContent = vt.GHOSTTY_CELL_SEMANTIC_OUTPUT;
    _ = vt.ghostty_cell_get(cell, vt.GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &content);
    return content != vt.GHOSTTY_CELL_SEMANTIC_OUTPUT;
}

/// Puts the mark on the cell. false on the alternate screen, which has no output to go back to, or on failure.
fn mark(self: *Session, ref: *vt.GhosttyTrackedGridRef, point: vt.GhosttyPoint) bool {
    if (!onPrimaryScreen(self)) return false;
    const result = if (ref.* == null)
        vt.ghostty_terminal_grid_ref_track(self.terminal, point, ref)
    else
        vt.ghostty_tracked_grid_ref_set(ref.*, self.terminal, point);
    return result == vt.GHOSTTY_SUCCESS;
}

/// Where the mark is, counted from the top of the scrollback; null once its row is gone.
fn place(ref: vt.GhosttyTrackedGridRef) ?vt.GhosttyPointCoordinate {
    return placeFrom(vt.GHOSTTY_POINT_TAG_SCREEN, ref);
}

/// The same, counted from what the tag names; null too when the mark is above that.
fn placeFrom(tag: vt.GhosttyPointTag, ref: vt.GhosttyTrackedGridRef) ?vt.GhosttyPointCoordinate {
    var point: vt.GhosttyPointCoordinate = undefined;
    return if (vt.ghostty_tracked_grid_ref_point(ref, tag, &point) == vt.GHOSTTY_SUCCESS) point else null;
}

fn onPrimaryScreen(self: *Session) bool {
    return self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN) == vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY;
}

fn cursor(self: *Session) struct { x: u16, y: u16 } {
    return .{ .x = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_X), .y = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_Y) };
}

fn screenPoint(at: vt.GhosttyPointCoordinate) vt.GhosttyPoint {
    return .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = at } };
}
