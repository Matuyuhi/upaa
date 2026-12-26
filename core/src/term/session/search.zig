//! The find bar's search through the screen and the scrollback of a Session.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Match = @import("../Match.zig").Match;

const alloc = std.heap.c_allocator;

/// Starts the find bar's search for needle through the screen and the scrollback, and selects the newest match.
/// ASCII letters match either case. A needle that matches the same way as the last one keeps its results. An empty
/// needle ends the search.
pub fn find(self: *Session, needle: []const u8) void {
    self.lock();
    defer self.unlock();
    if (needle.len == 0) {
        vt.ghostty_search_free(self.search);
        self.search = null;
        return;
    }
    if (self.search == null and vt.ghostty_search_new(null, &self.search, self.terminal) != vt.GHOSTTY_SUCCESS) return;
    const value: vt.GhosttyString = .{ .ptr = needle.ptr, .len = needle.len };
    _ = vt.ghostty_search_set(self.search, vt.GHOSTTY_SEARCH_OPT_NEEDLE, &value);
    // The search sees the screen only once fed, and only then has a match to select.
    _ = vt.ghostty_search_feed(self.search);
    var index: usize = 0;
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) != vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_search_select_next(self.search);
}

/// Selects the next older match (the next newer one with back), wrapping around, and scrolls to it if it is out of view.
pub fn findNext(self: *Session, back: bool) void {
    self.lock();
    defer self.unlock();
    if (self.search == null) return;
    _ = if (back) vt.ghostty_search_select_prev(self.search) else vt.ghostty_search_select_next(self.search);
}

/// How many matches the search has found so far. selected is set to the selected one's place, counted from the
/// newest (1), or 0 if none is selected.
pub fn findCount(self: *Session, selected: *usize) usize {
    selected.* = 0;
    if (self.search == null) return 0;
    var total: usize = 0;
    var index: usize = 0;
    _ = vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total);
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) == vt.GHOSTTY_SUCCESS) selected.* = index + 1;
    return total;
}

/// Brings the search up to date with the terminal and writes its matches in view to out. The caller holds the lock.
pub fn matchesInView(self: *Session, out: []Match) usize {
    _ = vt.ghostty_search_feed(self.search);
    var current = std.mem.zeroes(vt.GhosttySelection);
    const has_current = vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &current) == vt.GHOSTTY_SUCCESS;

    // Asked once for the count, then for the matches.
    var found: vt.GhosttySelectionBuffer = .{ .ptr = null, .cap = 0, .len = 0 };
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &found) != vt.GHOSTTY_OUT_OF_SPACE) return 0;
    const all = alloc.alloc(vt.GhosttySelection, found.len) catch return 0;
    defer alloc.free(all);
    found = .{ .ptr = all.ptr, .cap = all.len, .len = 0 };
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &found) != vt.GHOSTTY_SUCCESS) return 0;

    const cols = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS);
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    if (cols == 0 or rows == 0) return 0;
    var n: usize = 0;
    // The list can hold matches just outside the view, on the same page of the scrollback.
    for (all[0..found.len]) |match| {
        if (n == out.len) break;
        const start = inView(self, &match.start, rows);
        const end = inView(self, &match.end, rows);
        if (start == null and end == null) continue;
        out[n] = .{
            .start = start orelse .{ .x = 0, .y = 0 },
            .end = end orelse .{ .x = cols - 1, .y = rows - 1 },
            .selected = has_current and std.meta.eql(match.start, current.start) and std.meta.eql(match.end, current.end),
        };
        n += 1;
    }
    return n;
}

/// The cell in viewport coordinates, or null when it is out of view. The caller holds the lock.
fn inView(self: *Session, ref: *const vt.GhosttyGridRef, rows: u16) ?vt.GhosttyPointCoordinate {
    var point: vt.GhosttyPointCoordinate = undefined;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, ref, vt.GHOSTTY_POINT_TAG_VIEWPORT, &point) != vt.GHOSTTY_SUCCESS) return null;
    return if (point.y < rows) point else null;
}

/// Goes through the part of the scrollback that the last feed handed the search. It works on its own copy, so the lock
/// is not needed. Returns whether more of the scrollback is left for the next feed.
pub fn searchScrollback(self: *Session) bool {
    var status: vt.GhosttySearchStatus = vt.GHOSTTY_SEARCH_STATUS_RUNNING;
    while (status == vt.GHOSTTY_SEARCH_STATUS_RUNNING) {
        if (vt.ghostty_search_tick(self.search, &status) != vt.GHOSTTY_SUCCESS) return false;
    }
    return status == vt.GHOSTTY_SEARCH_STATUS_FEED_REQUIRED;
}
