const std = @import("std");
const vt = @import("ghostty");
const keymap = @import("core").keymap;

test "known and unknown key codes" {
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_A), keymap.fromMacKeyCode(0));
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_ARROW_UP), keymap.fromMacKeyCode(126));
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_UNIDENTIFIED), keymap.fromMacKeyCode(500));
}
