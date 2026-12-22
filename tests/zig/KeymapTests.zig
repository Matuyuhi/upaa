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

test "the function keys F1 to F20 are told apart (#415)" {
    // Carbon's kVK_F1 to kVK_F20.
    const codes = [_]u16{ 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90 };
    for (codes, 0..) |code, index| {
        const key = @as(vt.GhosttyKey, vt.GHOSTTY_KEY_F1) + @as(vt.GhosttyKey, @intCast(index));
        try std.testing.expectEqual(key, keymap.fromMacKeyCode(code));
    }
}
