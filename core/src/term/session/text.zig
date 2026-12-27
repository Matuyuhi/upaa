//! What a Session shows, as text or as VT sequences.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");

/// The live screen (without the scrollback) as plain text, with wrapped lines joined (#633), written to out. Returns the
/// full length.
pub fn plainText(self: *Session, out: []u8) ?usize {
    self.lock();
    defer self.unlock();
    const screen = toScreenEnd(self, activePoint(0, 0)) orelse return null;
    return self.format(&screen, out, .joined);
}

/// The text printed since the last call, for the links panel: as VT sequences, so that hyperlinks (OSC 8) come with
/// it, with wrapped lines joined. The first call gives the scrollback and the screen; each later one gives what
/// scrolled up into the scrollback since the call before, and the screen again; nothing if nothing was printed. Of
/// more than history_rows rows, the last ones, so a pane printing a long log does not hold the lock for all of it
/// (#88). On the alternate screen (full-screen programs) it is that screen alone. Writes as much of the end of the
/// text as fits in out; returns how much it wrote.
pub fn newText(self: *Session, out: []u8) usize {
    if (!self.printed.load(.acquire)) return 0;
    self.lock();
    defer self.unlock();
    const total = self.get(usize, vt.GHOSTTY_TERMINAL_DATA_TOTAL_ROWS);
    const primary = self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN) == vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY;

    // From the mark, or the last history_rows rows if fewer. The mark has no value once its row is dropped from the
    // scrollback (or cleared).
    var first = std.math.lossyCast(u32, total -| history_rows);
    var mark: vt.GhosttyPointCoordinate = undefined;
    if (primary and self.link_mark != null and vt.ghostty_tracked_grid_ref_point(self.link_mark, vt.GHOSTTY_POINT_TAG_SCREEN, &mark) == vt.GHOSTTY_SUCCESS)
        first = @max(first, mark.y);
    const top: vt.GhosttyPoint = if (primary) .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = .{ .x = 0, .y = first } } } else activePoint(0, 0);
    const range = toScreenEnd(self, top) orelse return 0;
    // Under the lock, so what feed writes after this comes next time; if a step above failed, this time is tried again.
    self.printed.store(false, .release);
    const n = self.format(&range, out, .vt) orelse 0;

    if (primary) {
        if (self.link_mark == null) {
            _ = vt.ghostty_terminal_grid_ref_track(self.terminal, activePoint(0, 0), &self.link_mark);
        } else {
            _ = vt.ghostty_tracked_grid_ref_set(self.link_mark, self.terminal, activePoint(0, 0));
        }
    }
    return @min(n, out.len);
}

/// The rows that history, newText and outputText read at most, from the bottom; with the 10 MiB scrollback that create sets, the
/// start of a long scrollback is left out without formatting it.
pub const history_rows = 5000;

/// The screen and the scrollback above it (the alternate screen alone while a full-screen program shows it), as VT
/// sequences with their styles and hyperlinks and wrapped lines joined, for a closed tab opened again (Options.screen).
/// Of the last history_rows rows, as many whole lines from the end as fit in out. Returns how much it wrote.
pub fn history(self: *Session, out: []u8) usize {
    // Reading the scrollback undoes its compression.
    defer self.wake(Session.wake_read);
    self.lock();
    defer self.unlock();
    const total = self.get(usize, vt.GHOSTTY_TERMINAL_DATA_TOTAL_ROWS);
    const first: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = .{ .x = 0, .y = std.math.lossyCast(u32, total -| history_rows) } } };
    const range = toScreenEnd(self, first) orelse return 0;
    const n = self.format(&range, out, .vt) orelse return 0;
    if (n <= out.len) return n;
    // Cut off at the start: the cut line goes, and each line after it starts with its own style.
    const line = std.mem.indexOf(u8, out, "\r\n") orelse return 0;
    const kept = out.len - line - 2;
    std.mem.copyForwards(u8, out[0..kept], out[line + 2 ..]);
    return kept;
}

/// Writes the text inside selection to out, and returns its full length. The caller holds the lock.
/// plain: each row its own line, and what does not fit in out cut off at the end.
/// joined: as plain, but wrapped lines joined.
/// vt: with its styles and hyperlinks, wrapped lines joined, each line ending in \r\n, and what does not fit cut off at the start.
pub fn format(self: *Session, selection: *const vt.GhosttySelection, out: []u8, comptime as: enum { plain, joined, vt }) ?usize {
    var formatter: vt.GhosttyFormatter = null;
    if (vt.ghostty_formatter_terminal_new(null, &formatter, self.terminal) != vt.GHOSTTY_SUCCESS) return null;
    defer vt.ghostty_formatter_free(formatter);
    _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_SELECTION, selection);
    if (as != .plain) {
        var unwrap = true;
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap);
    }
    if (as == .vt) {
        var emit: vt.GhosttyFormatterFormat = vt.GHOSTTY_FORMATTER_FORMAT_VT;
        // Not the palette, which the default adds: written into another terminal (history), it would hold that
        // terminal's colors and leave them out of a switch between light and dark mode.
        var extras: vt.GhosttyFormatterExtras = vt.GHOSTTY_FORMATTER_EXTRA_STYLE | vt.GHOSTTY_FORMATTER_EXTRA_HYPERLINK;
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_EMIT, &emit);
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_EXTRAS, &extras);
    }

    var buf: [*c]u8 = null;
    var n: usize = 0;
    if (vt.ghostty_formatter_format_alloc(formatter, null, &buf, &n) != vt.GHOSTTY_SUCCESS) return null;
    defer vt.ghostty_free(null, buf, n);

    const m = @min(n, out.len);
    const from = if (as == .vt) n - m else 0;
    if (m > 0) @memcpy(out[0..m], buf[from..][0..m]);
    return n;
}

/// From top to the last cell of the active screen (the screen without the scrollback), for format. The caller holds
/// the lock. null on failure.
fn toScreenEnd(self: *Session, top: vt.GhosttyPoint) ?vt.GhosttySelection {
    const end = activePoint(self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS) - 1, self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS) - 1);
    var range = std.mem.zeroes(vt.GhosttySelection);
    if (vt.ghostty_terminal_grid_ref(self.terminal, top, &range.start) != vt.GHOSTTY_SUCCESS) return null;
    if (vt.ghostty_terminal_grid_ref(self.terminal, end, &range.end) != vt.GHOSTTY_SUCCESS) return null;
    return range;
}

pub fn activePoint(x: u16, y: u16) vt.GhosttyPoint {
    return .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = x, .y = y } } };
}
