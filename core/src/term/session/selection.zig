//! The text selected in a Session, and the word under the pointer.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Pointer = @import("../Pointer.zig").Pointer;
const alloc = std.heap.c_allocator;

/// The selected text, written to out: a line that the screen wrapped as one line, as the program printed it, but a
/// rectangle row by row (#625). Returns the full length; 0 if nothing is selected.
pub fn selectionText(self: *Session, out: []u8) ?usize {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) != vt.GHOSTTY_SUCCESS) return 0;
    return if (selection.rectangle) self.format(&selection, out, .plain) else self.format(&selection, out, .joined);
}

/// Selects from one cell in view to another, with both.
pub fn selectCells(self: *Session, first: vt.GhosttyPointCoordinate, last: vt.GhosttyPointCoordinate) void {
    self.lock();
    defer self.unlock();
    var selection = std.mem.zeroes(vt.GhosttySelection);
    for ([_]vt.GhosttyPointCoordinate{ first, last }, [_]*vt.GhosttyGridRef{ &selection.start, &selection.end }) |cell, ref| {
        const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
        if (vt.ghostty_terminal_grid_ref(self.terminal, point, ref) != vt.GHOSTTY_SUCCESS) return;
    }
    _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    // As in selectAll.
    vt.ghostty_selection_gesture_reset(self.gesture, self.terminal);
}

pub fn selectAll(self: *Session) void {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    if (vt.ghostty_terminal_select_all(self.terminal, &selection) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
    // So that extending it goes by cells, whatever the last clicks selected.
    vt.ghostty_selection_gesture_reset(self.gesture, self.terminal);
}

pub fn selectNone(self: *Session) void {
    self.lock();
    defer self.unlock();
    _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, null);
}

/// Whether any text is selected.
pub fn hasSelection(self: *Session) bool {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    return vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == vt.GHOSTTY_SUCCESS;
}

/// What Look Up shows for the pointer (a force click or a three-finger tap): the selected text when the pointer is on
/// it and it lies on one row in view, as the caller lays a one-line copy of it over the cells, or else the word there,
/// wrapped lines joined, as a double click selects it. Writes as much as fits in out and returns the full length, 0 for
/// nothing. start is set to the viewport cell where the text begins; the pointer's cell when a word begins above the
/// view.
pub fn lookUpAt(self: *Session, p: Pointer, out: []u8, start: *vt.GhosttyPointCoordinate) usize {
    self.lock();
    defer self.unlock();

    const cell = p.cell();
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
    var ref: vt.GhosttyGridRef = undefined;
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return 0;
    var selection: vt.GhosttySelection = undefined;
    var on_selection = false;
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_terminal_selection_contains(self.terminal, &selection, point, &on_selection);
    // A selection dragged backward ends where it begins on screen.
    var ordered: vt.GhosttySelection = undefined;
    var first: vt.GhosttyPointCoordinate = undefined;
    var last: vt.GhosttyPointCoordinate = undefined;
    if (on_selection and
        vt.ghostty_terminal_selection_ordered(self.terminal, &selection, vt.GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) == vt.GHOSTTY_SUCCESS and
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.start, vt.GHOSTTY_POINT_TAG_VIEWPORT, &first) == vt.GHOSTTY_SUCCESS and
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.end, vt.GHOSTTY_POINT_TAG_VIEWPORT, &last) == vt.GHOSTTY_SUCCESS and
        first.y == last.y)
    {
        start.* = first;
        return self.format(&ordered, out, .plain) orelse 0;
    }

    const n = self.wordAt(ref, null, out, &selection);
    if (n == 0) return 0;
    start.* = cell;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, &selection.start, vt.GHOSTTY_POINT_TAG_VIEWPORT, &first) == vt.GHOSTTY_SUCCESS)
        start.* = first;
    return n;
}

/// The word at ref, ending at the given marks (Ghostty's default ones for null), written as linkAt writes it, and where
/// it is.
pub fn wordAt(self: *Session, ref: vt.GhosttyGridRef, boundaries: ?[]const u32, out: []u8, selection: *vt.GhosttySelection) usize {
    var word = std.mem.zeroes(vt.GhosttyTerminalSelectWordOptions);
    word.size = @sizeOf(vt.GhosttyTerminalSelectWordOptions);
    word.ref = ref;
    if (boundaries) |marks| {
        word.boundary_codepoints = marks.ptr;
        word.boundary_codepoints_len = marks.len;
    }
    if (vt.ghostty_terminal_select_word(self.terminal, &word, selection) != vt.GHOSTTY_SUCCESS) return 0;
    return self.format(selection, out, .joined) orelse 0;
}

/// Feeds a mouse event to the selection gesture and makes its result the terminal's selection.
/// Returns the autoscroll direction a drag asks for (GhosttySelectionGestureAutoscroll: 0 none, 1 up, 2 down).
/// The caller sends autoscroll events from a timer while it is not 0.
pub fn select(self: *Session, p: Pointer) u8 {
    self.lock();
    defer self.unlock();
    if (p.kind == .extend) holdFartherEnd(self, p);
    return gesture(self, p, .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = p.cell() } });
}

/// Starts the gesture anew at the end of the selection that is farther from the pointer, by cells, words or lines as it
/// went, so that a drag moves the nearer end. That is how a Shift-click extends a selection in macOS's text views (#699);
/// Ghostty always keeps the place of the first press. The caller holds the lock.
fn holdFartherEnd(self: *Session, p: Pointer) void {
    const screen = vt.GHOSTTY_POINT_TAG_SCREEN;
    var selection: vt.GhosttySelection = undefined;
    var ordered: vt.GhosttySelection = undefined;
    var pointer: vt.GhosttyGridRef = undefined;
    var first: vt.GhosttyPointCoordinate = undefined;
    var last: vt.GhosttyPointCoordinate = undefined;
    var under: vt.GhosttyPointCoordinate = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = p.cell() } };
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_selection_ordered(self.terminal, &selection, vt.GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_grid_ref(self.terminal, point, &pointer) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.start, screen, &first) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.end, screen, &last) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &pointer, screen, &under) != vt.GHOSTTY_SUCCESS) return;

    // The edges between cells, counted along the rows: the one nearest to the pointer, and the selection's two.
    const cols: usize = p.cols;
    const at = @as(usize, under.y) * cols + p.edge();
    const start = @as(usize, first.y) * cols + first.x;
    const end = @as(usize, last.y) * cols + last.x + 1;
    const from_start = at > start and (at >= end or inside: {
        // By characters, not cells, as the rest of a short line is nothing to a text view.
        const next: vt.GhosttyPoint = .{ .tag = screen, .value = .{ .coordinate = .{ .x = @intCast(at % cols), .y = @intCast(at / cols) } } };
        var after: vt.GhosttyGridRef = undefined;
        if (vt.ghostty_terminal_grid_ref(self.terminal, next, &after) != vt.GHOSTTY_SUCCESS) return;
        break :inside characters(self, ordered.start, ordered.end) > 2 * characters(self, after, ordered.end);
    });

    var clicks: u8 = 0;
    _ = vt.ghostty_selection_gesture_get(self.gesture, self.terminal, vt.GHOSTTY_SELECTION_GESTURE_DATA_CLICK_COUNT, &clicks);
    vt.ghostty_selection_gesture_reset(self.gesture, self.terminal);
    const held = if (from_start) first else last;
    var press = p;
    press.kind = .press;
    // On the outer edge of the cell, so that the cell itself is in the selection.
    press.x = @floatFromInt(p.padding_left + p.cell_width * held.x + if (from_start) 0 else p.cell_width - 1);
    for (0..@max(clicks, 1)) |_| _ = gesture(self, press, .{ .tag = screen, .value = .{ .coordinate = held } });
}

/// How many characters there are from a cell to another. The caller holds the lock.
fn characters(self: *Session, start: vt.GhosttyGridRef, end: vt.GhosttyGridRef) usize {
    var range = std.mem.zeroes(vt.GhosttySelection);
    range.start = start;
    range.end = end;
    const bytes = self.format(&range, &.{}, .joined) orelse return 0;
    const text = alloc.alloc(u8, bytes) catch return bytes;
    defer alloc.free(text);
    _ = self.format(&range, text, .joined);
    return std.unicode.utf8CountCodepoints(text) catch bytes;
}

/// Feeds the gesture the event at a cell, which the pointer is over but for a press of holdFartherEnd, and makes its result
/// the terminal's selection. Returns what select does. The caller holds the lock.
fn gesture(self: *Session, p: Pointer, point: vt.GhosttyPoint) u8 {
    const kind: vt.GhosttySelectionGestureEventType = switch (p.kind) {
        .press => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_PRESS,
        .drag, .extend => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_DRAG,
        .release => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_RELEASE,
        .autoscroll => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_AUTOSCROLL_TICK,
    };
    var event: vt.GhosttySelectionGestureEvent = null;
    if (vt.ghostty_selection_gesture_event_new(null, &event, kind) != vt.GHOSTTY_SUCCESS) return 0;
    defer vt.ghostty_selection_gesture_event_free(event);

    var cell = p.cell();
    var ref: vt.GhosttyGridRef = undefined;
    const has_ref = vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) == vt.GHOSTTY_SUCCESS;
    var position: vt.GhosttySurfacePosition = .{ .x = p.x, .y = p.y };
    var geometry: vt.GhosttySelectionGestureGeometry = .{ .columns = p.cols, .cell_width = p.cell_width, .padding_left = p.padding_left, .screen_height = p.screen_height };
    var time_ns = p.time_ns;
    var repeat_interval_ns = p.repeat_interval_ns;
    var repeat_distance = p.repeat_distance;
    var rectangle = p.rectangle;

    if (has_ref and p.kind != .autoscroll) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REF, &ref);
    if (p.kind != .release) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position);
    if (p.kind == .press) {
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_TIME_NS, &time_ns);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_INTERVAL_NS, &repeat_interval_ns);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_DISTANCE, &repeat_distance);
    }
    if (p.kind == .drag or p.kind == .extend or p.kind == .autoscroll) {
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &geometry);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_RECTANGLE, &rectangle);
    }
    if (p.kind == .autoscroll) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_VIEWPORT, &cell);

    var selection: vt.GhosttySelection = undefined;
    switch (vt.ghostty_selection_gesture_event(self.gesture, self.terminal, event, &selection)) {
        vt.GHOSTTY_SUCCESS => _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection),
        // A plain click selects nothing and clears the old selection.
        vt.GHOSTTY_NO_VALUE => if (p.kind == .press) {
            _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, null);
        },
        else => {},
    }

    var autoscroll: vt.GhosttySelectionGestureAutoscroll = vt.GHOSTTY_SELECTION_GESTURE_AUTOSCROLL_NONE;
    _ = vt.ghostty_selection_gesture_get(self.gesture, self.terminal, vt.GHOSTTY_SELECTION_GESTURE_DATA_AUTOSCROLL, &autoscroll);
    return @intCast(autoscroll);
}
