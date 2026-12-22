const std = @import("std");
const vt = @import("ghostty");
const keymap = @import("core").keymap;

test "known and unknown key codes" {
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_A), keymap.fromMacKeyCode(0));
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_ARROW_UP), keymap.fromMacKeyCode(126));
    try std.testing.expectEqual(@as(vt.GhosttyKey, vt.GHOSTTY_KEY_UNIDENTIFIED), keymap.fromMacKeyCode(500));
}

test "no two key codes are the same key" {
    var seen: [256]vt.GhosttyKey = undefined;
    for (&seen, 0..) |*key, code| {
        key.* = keymap.fromMacKeyCode(@intCast(code));
        if (key.* == vt.GHOSTTY_KEY_UNIDENTIFIED) continue;
        try std.testing.expect(std.mem.indexOfScalar(vt.GhosttyKey, seen[0..code], key.*) == null);
    }
}
