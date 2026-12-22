//! The find bar's search.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const Match = Session.Match;

test "the find bar's search finds the matches in view and moves between them" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo one-upaa two-upaa; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "two-upaa", &out);

    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [8]Match = undefined;
    var selected: usize = 0;

    // ASCII letters match either case. The newest match is selected first.
    self.find("UPAA");
    var update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 2), update.matches);
    try std.testing.expectEqual(@as(usize, 2), self.findCount(&selected));
    try std.testing.expectEqual(@as(usize, 1), selected);
    try std.testing.expect(matches[0].selected != matches[1].selected);
    const first = if (matches[0].selected) matches[0] else matches[1];
    try std.testing.expectEqual(@as(u16, 4), first.end.x - first.start.x + 1);

    // Next goes to the other one; the count stays.
    self.findNext(false);
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 2), self.findCount(&selected));
    try std.testing.expectEqual(@as(usize, 2), selected);
    const second = if (matches[0].selected) matches[0] else matches[1];
    try std.testing.expect(!std.meta.eql(first.start, second.start));

    self.find("");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 0), update.matches);
    try std.testing.expectEqual(@as(usize, 0), self.findCount(&selected));
}
