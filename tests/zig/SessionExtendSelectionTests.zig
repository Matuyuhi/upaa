//! Extending the selection as a Shift-click does (#699).
const std = @import("std");
const Session = @import("core").Session;
const Pointer = Session.Pointer;

const cols = 20;
const rows = 3;
const cell_width = 10;
const cell_height = 20;
/// Longer than the clicks of a double click are apart.
const pause_ms = 1000;

/// Uses the mouse on a session of its own, whose cells are 10 x 20 pixels.
const Mouse = struct {
    session: *Session,
    time_ms: u64 = 0,
    rectangle: bool = false,

    fn over(printed: []const u8) !Mouse {
        const session = try Session.create(.{ .size = .{ .cols = cols, .rows = rows }, .command = "read _" });
        session.feed(printed);
        return .{ .session = session };
    }

    /// At an edge between columns, 0 for the left one of the first.
    fn send(self: *Mouse, kind: Pointer.Kind, edge: u32, row: u32) void {
        _ = self.session.select(.{
            .kind = kind,
            .rectangle = self.rectangle,
            .x = @floatFromInt(edge * cell_width),
            .y = @floatFromInt(row * cell_height + cell_height / 2),
            .time_ns = self.time_ms * std.time.ns_per_ms,
            .repeat_interval_ns = pause_ms / 2 * std.time.ns_per_ms,
            .repeat_distance = cell_width,
            .cols = cols,
            .rows = rows,
            .cell_width = cell_width,
            .cell_height = cell_height,
            .screen_width = cols * cell_width,
            .screen_height = rows * cell_height,
        });
    }

    fn drag(self: *Mouse, from: u32, from_row: u32, to: u32, to_row: u32) void {
        self.time_ms += pause_ms;
        self.send(.press, from, from_row);
        self.send(.drag, to, to_row);
        self.send(.release, to, to_row);
    }

    fn click(self: *Mouse, edge: u32, row: u32, times: usize) void {
        self.time_ms += pause_ms;
        for (0..times) |_| {
            self.send(.press, edge, row);
            self.send(.release, edge, row);
        }
    }

    fn extend(self: *Mouse, edge: u32, row: u32) void {
        self.time_ms += pause_ms;
        self.send(.extend, edge, row);
        self.send(.release, edge, row);
    }

    fn expectSelected(self: *Mouse, text: []const u8) !void {
        var out: [256]u8 = undefined;
        try std.testing.expectEqualStrings(text, out[0..self.session.selectionText(&out).?]);
    }
};

test "extending moves the end nearer to the pointer, wherever the selection was begun" {
    var mouse = try Mouse.over("one two three\r\nfour five six");
    defer mouse.session.destroy();
    for ([_][2]u32{ .{ 4, 7 }, .{ 7, 4 } }) |ends| {
        mouse.drag(ends[0], 0, ends[1], 0);
        try mouse.expectSelected("two");
        mouse.extend(1, 0);
        try mouse.expectSelected("ne two");
        mouse.extend(13, 0);
        try mouse.expectSelected("ne two three");
        // Inside it, each end to what is nearer to it.
        mouse.extend(4, 0);
        try mouse.expectSelected("two three");
        mouse.extend(11, 0);
        try mouse.expectSelected("two thr");
        // On another row.
        mouse.extend(4, 1);
        try mouse.expectSelected("two three\nfour");
    }
}

test "a drag that goes on from extending keeps the other end" {
    var mouse = try Mouse.over("one two three");
    defer mouse.session.destroy();
    mouse.drag(4, 0, 7, 0);
    mouse.time_ms += pause_ms;
    mouse.send(.extend, 1, 0);
    mouse.send(.drag, 5, 0);
    try mouse.expectSelected("wo");
    mouse.send(.drag, 13, 0);
    mouse.send(.release, 13, 0);
    // Past the end it kept, it selects on the other side of that.
    try mouse.expectSelected(" three");
}

test "extending goes by words after a double click, by lines after a triple click, and by cells after selecting everything" {
    var mouse = try Mouse.over("one two three\r\nfour five six");
    defer mouse.session.destroy();
    mouse.click(5, 0, 2);
    try mouse.expectSelected("two");
    mouse.extend(10, 0);
    try mouse.expectSelected("two three");
    mouse.extend(1, 0);
    try mouse.expectSelected("one two three");
    mouse.click(5, 0, 3);
    try mouse.expectSelected("one two three");
    mouse.extend(7, 1);
    try mouse.expectSelected("one two three\nfour five six");
    mouse.session.selectAll();
    mouse.extend(5, 0);
    try mouse.expectSelected("wo three\nfour five six");
}

test "extending reaches from an end that has scrolled out of view" {
    var mouse = try Mouse.over("one two\r\nthree");
    defer mouse.session.destroy();
    mouse.drag(4, 0, 7, 0);
    mouse.session.feed("\r\nfour\r\nfive\r\nsix seven");
    mouse.extend(3, 2);
    try mouse.expectSelected("two\nthree\nfour\nfive\nsix");
}

test "a rectangle is extended from its farther corner" {
    var mouse = try Mouse.over("abcdef\r\nghijkl\r\nmnopqr");
    defer mouse.session.destroy();
    mouse.rectangle = true;
    mouse.drag(1, 0, 3, 1);
    try mouse.expectSelected("bc\nhi");
    mouse.extend(5, 2);
    try mouse.expectSelected("bcde\nhijk\nnopq");
}
