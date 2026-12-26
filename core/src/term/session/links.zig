//! The web address, or the line of a file, under the pointer in a Session.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Match = @import("../Match.zig").Match;
const Pointer = @import("../Pointer.zig").Pointer;

const alloc = std.heap.c_allocator;

/// Where a word ends when looking for a web address under the pointer: spaces, and marks that usually stand around an
/// address in text (quotes, angle brackets, a table's borders). Not those of the default word boundaries, such as
/// : / [ ] and the parentheses some addresses hold.
const link_boundaries = [_]u32{ ' ', '\t', '　', '"', '`', '<', '>', '|', '│' };
/// Also square brackets, for a word that holds a Markdown link such as [![image](address)](address), so that the word
/// is the address clicked.
const markdown_link_boundaries = link_boundaries ++ [_]u32{ '[', ']' };

/// What may be a web address or the line of a file under the pointer, for Cmd-click: the target of a hyperlink (OSC 8)
/// there, or else the word there, wrapped lines joined, for the caller to find either in. Writes as much as fits in out;
/// returns the full length, 0 if there is nothing. A word that holds a Markdown link is cut to the part under the pointer
/// only when out holds it whole, so with a short out the length can be more than the next call writes. at gets the byte of
/// the word that the pointer is on, or the length for a hyperlink, all of which it is on, and for a word that does not fit
/// in out.
pub fn linkAt(self: *Session, p: Pointer, out: []u8, at: *usize) usize {
    self.lock();
    defer self.unlock();

    var ref: vt.GhosttyGridRef = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = p.cell() } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return 0;

    var n: usize = 0;
    switch (vt.ghostty_grid_ref_hyperlink_uri(&ref, out.ptr, out.len, &n)) {
        vt.GHOSTTY_SUCCESS, vt.GHOSTTY_OUT_OF_SPACE => if (n > 0) {
            at.* = n;
            return n;
        },
        else => {},
    }
    var selection: vt.GhosttySelection = undefined;
    n = linkWord(self, ref, out, &selection);
    if (n > 0) at.* = if (n <= out.len) byteInWord(self, out[0..n], &selection, ref) else n;
    return n;
}

/// Underlines address, the part that the caller found in linkAt's text, where it is under the pointer (or the
/// whole hyperlink there), until the next call. A null pointer, or an address not there, takes the underline off. Returns whether what is
/// underlined changed.
pub fn underlineLink(self: *Session, p: ?Pointer, address: []const u8) bool {
    self.lock();
    defer self.unlock();
    const old = self.underlined_link;
    self.underlined_link = if (p) |pointer| linkSpan(self, pointer, address) else null;
    return !std.meta.eql(old, self.underlined_link);
}

/// Where address is under the pointer, in viewport cells: the cells in view of the hyperlink (OSC 8) there, or of the
/// address's part of the word there. The caller holds the lock.
fn linkSpan(self: *Session, p: Pointer, address: []const u8) ?Match {
    const cols = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS);
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    if (address.len == 0 or cols == 0 or rows == 0) return null;
    const cell = p.cell();
    var ref: vt.GhosttyGridRef = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return null;

    // A hyperlink: all of it, whatever part of its target the caller took as the address.
    var uri_len: usize = 0;
    _ = vt.ghostty_grid_ref_hyperlink_uri(&ref, null, 0, &uri_len);
    if (uri_len > 0) {
        // The target, then room to read another cell's, one byte longer so a longer one does not fit and does not
        // count as the same.
        const both = alloc.alloc(u8, 2 * uri_len + 1) catch return null;
        defer alloc.free(both);
        const target = both[0..uri_len];
        if (vt.ghostty_grid_ref_hyperlink_uri(&ref, target.ptr, target.len, &uri_len) != vt.GHOSTTY_SUCCESS) return null;
        const at = @as(usize, cell.y) * cols + cell.x;
        var first = at;
        while (first > 0 and linksTo(self, first - 1, cols, target, both[uri_len..])) first -= 1;
        var last = at;
        while (last + 1 < @as(usize, cols) * rows and linksTo(self, last + 1, cols, target, both[uri_len..])) last += 1;
        return cellSpan(first, last, cols);
    }

    // The word whole, however long, as linkAt gives it to the caller: asked once for the length, then for the text.
    var selection: vt.GhosttySelection = undefined;
    var none: [0]u8 = .{};
    const text = alloc.alloc(u8, linkWord(self, ref, &none, &selection)) catch return null;
    defer alloc.free(text);
    const n = linkWord(self, ref, text, &selection);
    if (n == 0 or n > text.len) return null;
    const pointed = byteInWord(self, text[0..n], &selection, ref);
    // The one that the pointer is on, when the word holds the same address more than once.
    var offset = std.mem.indexOf(u8, text[0..n], address) orelse return null;
    var next: ?usize = offset;
    while (next) |found| : (next = std.mem.indexOfPos(u8, text[0..n], found + 1, address)) {
        if (found > pointed) break;
        offset = found;
    }
    // Counted in cells of the whole screen, as the word can run on into the scrollback above the view or below it,
    // then cut to the view. Wrapped lines are joined in the text, so the cells run on from row to row.
    const here = onScreen(self, &ref) orelse return null;
    const top = (@as(usize, here.y) - cell.y) * cols;
    const tail = offset + lastCharacter(address);
    const start = cellInWord(self, text[0..n], &selection, offset, cols) orelse return null;
    const end = cellInWord(self, text[0..n], &selection, tail, cols) orelse return null;
    const first = @max(start, top);
    const last = @min(end + @intFromBool(wideAt(self, end, cols) == vt.GHOSTTY_CELL_WIDE_WIDE), top + @as(usize, cols) * rows - 1);
    return if (first <= last) cellSpan(first - top, last - top, cols) else null;
}

/// The byte of the word, whose text this is, where the character at ref starts. Read from the screen up to ref, as cells do
/// not tell it: a wide character that does not fit at a row's end leaves the last cell empty. The caller holds the lock.
fn byteInWord(self: *Session, text: []const u8, word: *const vt.GhosttySelection, ref: vt.GhosttyGridRef) usize {
    var up_to = word.*;
    up_to.end = ref;
    var none: [0]u8 = .{};
    return lastCharacter(text[0..@min(self.format(&up_to, &none, .joined) orelse 0, text.len)]);
}

/// The first cell of the character at a byte of the word, counted across the rows of the whole screen: the first one that
/// byteInWord does not give an earlier byte for. The caller holds the lock.
fn cellInWord(self: *Session, text: []const u8, word: *const vt.GhosttySelection, byte: usize, cols: u16) ?usize {
    const start = onScreen(self, &word.start) orelse return null;
    const end = onScreen(self, &word.end) orelse return null;
    var low = @as(usize, start.y) * cols + start.x;
    var high = @as(usize, end.y) * cols + end.x;
    while (low < high) {
        const middle = low + (high - low) / 2;
        if (byteInWord(self, text, word, refAt(self, middle, cols) orelse return null) < byte) low = middle + 1 else high = middle;
    }
    // Not the empty cell that a wide character leaves at a row's end: byteInWord counts it as that character's.
    return if (wideAt(self, low, cols) == vt.GHOSTTY_CELL_WIDE_SPACER_HEAD) low + 1 else low;
}

/// The cell, counted across the rows of the whole screen. The caller holds the lock.
fn refAt(self: *Session, cell: usize, cols: u16) ?vt.GhosttyGridRef {
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = .{ .x = @intCast(cell % cols), .y = @intCast(cell / cols) } } };
    var ref: vt.GhosttyGridRef = undefined;
    return if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) == vt.GHOSTTY_SUCCESS) ref else null;
}

/// Whether the cell, counted as in refAt, is a half of a wide character, or the empty one before it. The caller holds the
/// lock.
fn wideAt(self: *Session, cell: usize, cols: u16) vt.GhosttyCellWide {
    var wide: vt.GhosttyCellWide = vt.GHOSTTY_CELL_WIDE_NARROW;
    const ref = refAt(self, cell, cols) orelse return wide;
    var raw: vt.GhosttyCell = undefined;
    if (vt.ghostty_grid_ref_cell(&ref, &raw) == vt.GHOSTTY_SUCCESS) _ = vt.ghostty_cell_get(raw, vt.GHOSTTY_CELL_DATA_WIDE, &wide);
    return wide;
}

/// The byte where the last character of text starts.
fn lastCharacter(text: []const u8) usize {
    var start: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (true) {
        const next = it.i;
        // Marks of no width of their own belong to the character before them.
        if (vt.ghostty_unicode_codepoint_width(it.nextCodepoint() orelse return start) > 0) start = next;
    }
}

/// The cell on the whole screen, the scrollback included. The caller holds the lock.
fn onScreen(self: *Session, ref: *const vt.GhosttyGridRef) ?vt.GhosttyPointCoordinate {
    var point: vt.GhosttyPointCoordinate = undefined;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, ref, vt.GHOSTTY_POINT_TAG_SCREEN, &point) != vt.GHOSTTY_SUCCESS) return null;
    return point;
}

/// The hyperlink at viewport cell index (counted across the rows) links to target. buf is for reading it, one byte
/// longer than target. The caller holds the lock.
fn linksTo(self: *Session, index: usize, cols: u16, target: []const u8, buf: []u8) bool {
    var ref: vt.GhosttyGridRef = undefined;
    const coordinate: vt.GhosttyPointCoordinate = .{ .x = @intCast(index % cols), .y = @intCast(index / cols) };
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = coordinate } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return false;
    var n: usize = 0;
    if (vt.ghostty_grid_ref_hyperlink_uri(&ref, buf.ptr, buf.len, &n) != vt.GHOSTTY_SUCCESS) return false;
    return std.mem.eql(u8, buf[0..n], target);
}

/// Viewport cells first to last, counted across the rows.
fn cellSpan(first: usize, last: usize, cols: u16) Match {
    return .{
        .start = .{ .x = @intCast(first % cols), .y = @intCast(first / cols) },
        .end = .{ .x = @intCast(last % cols), .y = @intCast(last / cols) },
    };
}

/// The word at ref that may hold a web address, written as linkAt writes it, and where it is.
fn linkWord(self: *Session, ref: vt.GhosttyGridRef, out: []u8, selection: *vt.GhosttySelection) usize {
    const n = self.wordAt(ref, &link_boundaries, out, selection);
    if (std.mem.indexOf(u8, out[0..@min(n, out.len)], "](") == null) return n;
    return self.wordAt(ref, &markdown_link_boundaries, out, selection);
}
