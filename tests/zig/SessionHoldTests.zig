//! The screen while a program holds it (synchronized output).
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;
const Match = Session.Match;
const hold_limit_ms = Session.hold_limit_ms;

test "the screen stays while a program holds it (synchronized output), for hold_limit_ms at most (#311)" {
    // The program prints nothing by itself, so the test feeds the terminal what one would.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "read _" });
    defer self.destroy();
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [1]Match = undefined;
    // Whether the render state took a changed screen since the last look.
    const Screen = struct {
        fn changed(of: vt.GhosttyRenderState) bool {
            var dirty: vt.GhosttyRenderStateDirty = vt.GHOSTTY_RENDER_STATE_DIRTY_FALSE;
            _ = vt.ghostty_render_state_get(of, vt.GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty);
            _ = vt.ghostty_render_state_clean(of);
            return dirty != vt.GHOSTTY_RENDER_STATE_DIRTY_FALSE;
        }
    };

    // A hold that began before the render state had any screen does not leave it empty.
    self.feed("\x1b[?2026hfirst");
    var update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));
    self.feed("\x1b[?2026l");
    _ = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    _ = Screen.changed(state);

    // Half of the next screen is drawn: the one shown stays.
    self.feed("\x1b[?2026h\x1b[2J\x1b[Hsec");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expect(update.hold_ms > 0 and update.hold_ms <= hold_limit_ms);
    try std.testing.expect(!Screen.changed(state));

    // The program lets go, and the whole screen comes.
    self.feed("ond\x1b[?2026l");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));

    // A program that never lets go holds the screen only as long as it may. Then the mode is off again, so its next
    // hold counts.
    self.feed("\x1b[?2026hthird");
    self.hold_started_ms.? -= hold_limit_ms;
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));
    try std.testing.expectEqual(@as(?u64, null), self.hold_started_ms);
    self.feed("\x1b[?2026h");
    try std.testing.expect(self.hold_started_ms != null);

    // A resize ends a hold, so the screen comes in its new size.
    self.resize(.{ .cols = 30, .rows = 3 }, 8, 16);
    try std.testing.expectEqual(@as(?u64, null), self.hold_started_ms);
}
