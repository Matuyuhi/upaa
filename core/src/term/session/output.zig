//! What the shell's last command printed, or the one that runs so far, for a Claude Code beside it (#702). Only with zsh and
//! fish, whose startup files report where each command starts and ends (commands.zig).
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Output = @import("../Output.zig").Output;
const ShellCommand = @import("../ShellCommand.zig");
const text = @import("text.zig");

/// A command starts at the cursor. The caller holds the lock, as for outputEnded.
pub fn outputStarted(self: *Session) void {
    const output = &self.output;
    const at = cursor(self);
    output.ended = false;
    output.typed_len = self.command.typed_len;
    @memcpy(output.typed[0..output.typed_len], self.command.typed[0..output.typed_len]);
    output.started = mark(self, &output.start, text.activePoint(at.x, at.y));
    output.has_prompt = false;
    if (at.y == 0) return;
    const over = text.activePoint(0, at.y - 1);
    output.has_prompt = isTyped(self, over) and mark(self, &output.prompt, over);
}

/// Whether the command that runs has printed nothing yet, and nothing was typed for it: the cursor is still where it started.
/// The caller holds the lock.
pub fn outputIsEmpty(self: *Session) bool {
    if (!self.output.started or !onPrimaryScreen(self)) return false;
    const start = (placeOnScreen(self.output.start) orelse return false).value.coordinate;
    const at = cursor(self);
    return at.x == 0 and start.x == 0 and start.y == at.y;
}

/// The output starts at the cursor after all, under a line of upaa's own. The caller holds the lock.
pub fn moveOutputStart(self: *Session) void {
    const at = cursor(self);
    _ = mark(self, &self.output.start, text.activePoint(at.x, at.y));
}

/// Every sequence that erases a part of the screen (ED) ends with this.
const erase_final = 'J';

/// Writes what the shell and its commands print to the terminal. While the prompt is over the output, it stops after each
/// sequence that may have cleared the screen, to move the start's mark there. Nothing is looked for once the prompt has
/// scrolled away, so a long output is not slowed down, nor in a shell that does not report. The caller holds the lock.
pub fn writeOutput(self: *Session, bytes: []const u8) void {
    var rest = bytes;
    while (self.output.has_prompt or atReportedPrompt(self)) {
        const end = (std.mem.indexOfScalar(u8, rest, erase_final) orelse break) + 1;
        vt.ghostty_terminal_vt_write(self.terminal, rest.ptr, end);
        rest = rest[end..];
        moveClearedStart(self);
    }
    vt.ghostty_terminal_vt_write(self.terminal, rest.ptr, rest.len);
}

/// Whether the shell is at its prompt, by its reports, so that a command's start may come together with what the command
/// prints: it has reported its jobs, which it takes back right before a command, or how the last command ended, which fish
/// does not before the first one.
fn atReportedPrompt(self: *Session) bool {
    return self.job_count >= 0 or (self.command.code != null and self.command.started_ms == null);
}

/// Moves the start's mark up when the command has just cleared the screen, as in "clear && ls", which erases the prompt and
/// leaves the mark where it was: to the top, or under what is still there when only the screen's end was erased.
fn moveClearedStart(self: *Session) void {
    const output = &self.output;
    if (!output.has_prompt or !onPrimaryScreen(self)) return;
    const at = placeOnScreen(output.prompt);
    output.has_prompt = if (at) |prompt| isTyped(self, prompt) else false;
    if (at == null or output.has_prompt) return;
    var first = at.?.value.coordinate.y;
    while (first > 0 and isBlank(self, @intCast(first - 1))) first -= 1;
    _ = mark(self, &output.start, text.activePoint(0, @intCast(first)));
}

/// Whether a row of the screen has no text.
fn isBlank(self: *Session, y: u16) bool {
    for (0..self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS)) |x| {
        const raw = cell(self, text.activePoint(@intCast(x), y)) orelse continue;
        var has_text = false;
        _ = vt.ghostty_cell_get(raw, vt.GHOSTTY_CELL_DATA_HAS_TEXT, &has_text);
        if (has_text) return false;
    }
    return true;
}

/// The terminal has another size, and may have taken the prompt back from the scrollback. The caller holds the lock.
pub fn outputResized(self: *Session) void {
    if (!self.output.started or !onPrimaryScreen(self)) return;
    self.output.has_prompt = if (placeOnScreen(self.output.prompt)) |prompt| isTyped(self, prompt) else false;
}

/// It ended at the cursor. A program that was killed on the alternate screen leaves it there, with nothing to mark.
pub fn outputEnded(self: *Session, code: i32) void {
    const output = &self.output;
    if (!output.started) return;
    const at = cursor(self);
    // At the row's end, the cursor stays on the last character until the next one.
    const on_last = self.get(bool, vt.GHOSTTY_TERMINAL_DATA_CURSOR_PENDING_WRAP);
    output.end_inside_row = at.x > 0;
    output.ended = mark(self, &output.end, text.activePoint(if (on_last) at.x else at.x -| 1, at.y));
    output.started = false;
    output.has_prompt = false;
    output.code = code;
    output.id += 1;
}

/// The last command's output, null while one runs, after one that printed nothing, and once the screen was cleared.
pub fn lastOutput(self: *Session) ?Output {
    self.lock();
    defer self.unlock();
    return describe(self, self.output.id);
}

/// What the command that runs has printed so far (#809), null without one and while it has printed nothing or shows a
/// full-screen program. It has the id that the output will have when the command ends, with more in it by then.
pub fn outputSoFar(self: *Session) ?Output {
    self.lock();
    defer self.unlock();
    return describe(self, self.output.id + 1);
}

/// The output with this id. The caller holds the lock.
fn describe(self: *Session, id: u64) ?Output {
    const range = outputRange(self, id) orelse return null;
    const view = self.get(vt.GhosttyTerminalScrollbar, vt.GHOSTTY_TERMINAL_DATA_SCROLLBAR);
    const rows = range.last.y - range.first.y + 1;
    return .{
        .id = id,
        .top = @as(i64, range.first.y) - @as(i64, @intCast(view.offset)),
        .rows = rows,
        .code = self.output.code,
        .cut = range.cut or rows > text.history_rows,
        .typed_cut = self.output.typed_len == ShellCommand.typed_max,
    };
}

/// The text of the output with this id, with wrapped lines joined, written to out: of a long one, the last history_rows
/// rows. Returns the full length, 0 when it is neither the last output nor
/// that of the command that runs.
pub fn outputText(self: *Session, id: u64, out: []u8) usize {
    // Reading the scrollback undoes its compression.
    defer self.wake(Session.wake_read);
    self.lock();
    defer self.unlock();
    const range = outputRange(self, id) orelse return 0;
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
    if (!(id == self.output.id and self.output.ended) and !(id == self.output.id + 1 and isRunning(self))) return 0;
    const typed = self.output.typed[0..self.output.typed_len];
    const n = @min(typed.len, out.len);
    @memcpy(out[0..n], typed[0..n]);
    return typed.len;
}

const Range = struct { first: vt.GhosttyPointCoordinate, last: vt.GhosttyPointCoordinate, cut: bool };

/// Whether a command runs whose start is known. One that was stopped (Ctrl-Z) has not ended, but does not run.
fn isRunning(self: *Session) bool {
    return self.output.started and self.command.started_ms != null;
}

/// From the first cell of the output with this id to its last one, counted from the top of the scrollback. null without one.
/// The caller holds the lock.
fn outputRange(self: *Session, id: u64) ?Range {
    if (id == self.output.id) return endedRange(self);
    return if (id == self.output.id + 1) rangeSoFar(self) else null;
}

/// Of the command that runs, to the last row of the screen with text: the cursor may be over it, in a display of several
/// lines that is drawn again and again.
fn rangeSoFar(self: *Session) ?Range {
    if (!isRunning(self) or !onPrimaryScreen(self)) return null;
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    var blank: u16 = 0;
    while (blank < rows and isBlank(self, rows - 1 - blank)) blank += 1;
    const end = std.math.lossyCast(u32, self.get(usize, vt.GHOSTTY_TERMINAL_DATA_TOTAL_ROWS) -| blank);
    const start = place(self.output.start);
    const first: vt.GhosttyPointCoordinate = start orelse .{ .x = 0, .y = 0 };
    if (end <= first.y) return null;
    const last_column = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS) - 1;
    return .{ .first = first, .last = .{ .x = last_column, .y = end - 1 }, .cut = start == null };
}

/// Of the last command that ended.
fn endedRange(self: *Session) ?Range {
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
    var content: vt.GhosttyCellSemanticContent = vt.GHOSTTY_CELL_SEMANTIC_OUTPUT;
    _ = vt.ghostty_cell_get(cell(self, point) orelse return false, vt.GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &content);
    return content != vt.GHOSTTY_CELL_SEMANTIC_OUTPUT;
}

fn cell(self: *Session, point: vt.GhosttyPoint) ?vt.GhosttyCell {
    var ref = std.mem.zeroes(vt.GhosttyGridRef);
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return null;
    var raw: vt.GhosttyCell = undefined;
    return if (vt.ghostty_grid_ref_cell(&ref, &raw) == vt.GHOSTTY_SUCCESS) raw else null;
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
    var point: vt.GhosttyPointCoordinate = undefined;
    return if (vt.ghostty_tracked_grid_ref_point(ref, vt.GHOSTTY_POINT_TAG_SCREEN, &point) == vt.GHOSTTY_SUCCESS) point else null;
}

/// Where the mark is on the screen; null too when it is in the scrollback.
fn placeOnScreen(ref: vt.GhosttyTrackedGridRef) ?vt.GhosttyPoint {
    var point: vt.GhosttyPointCoordinate = undefined;
    if (vt.ghostty_tracked_grid_ref_point(ref, vt.GHOSTTY_POINT_TAG_ACTIVE, &point) != vt.GHOSTTY_SUCCESS) return null;
    return .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = point } };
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
