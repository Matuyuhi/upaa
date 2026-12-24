//! What the program gets for keys, pastes and the keyboard's coming and going.
const std = @import("std");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const waitForPrograms = @import("waitForPrograms.zig").waitForPrograms;
const KeyEvent = Session.KeyEvent;
const PasteResult = Session.PasteResult;

fn typeText(self: *Session, text: []const u8) void {
    for (text) |ch| self.key(.{ .key_code = 0xFFFF, .action = .press, .text = @ptrCast(&ch), .text_len = 1 });
}

test "keys are encoded for the child" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    // Ctrl+C (keycode 8 is C) stops sleep, and the next command runs.
    typeText(self, "sleep 100");
    self.key(.{ .key_code = 36, .action = .press });
    try waitForPrograms(self, "sleep\n");
    self.key(.{ .key_code = 8, .action = .press, .mods = KeyEvent.Mods.ctrl, .unshifted_codepoint = 'c' });
    try waitForPrograms(self, "");
    typeText(self, "echo key-$((1+1))");
    self.key(.{ .key_code = 36, .action = .press });
    try waitForText(self, "key-2", &out);
}

test "a line typed for the user while the shell starts shows only at its prompt (#483)" {
    // The sleep stands for a slow startup file.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "sleep 0.3; exec /bin/bash --norc" });
    defer self.destroy();
    // As a login shell that is bash has.
    self.pty.edits_lines = true;
    self.write("echo upaa-$((40+2))\r");
    var out: [4096]u8 = undefined;
    try waitForText(self, "upaa-42", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expectEqual(1, std.mem.count(u8, out[0..@min(n, out.len)], "echo upaa-$((40+2))"));
}

test "a line typed for the user stays where the shell does not show it itself" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read line; echo \"got ${#line}\"; read _" });
    defer self.destroy();
    self.write("typed\r");
    var out: [4096]u8 = undefined;
    try waitForText(self, "typed\ngot 5", &out);
}

test "Option types as Alt only in a press that says so" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "stty raw -echo; echo ready; head -c 5 | od -An -tx1 | tr -s ' '; read _",
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    // Option-B (keycode 11 is B): ESC b as Alt, and ∫ (e2 88 ab) as the character Option types.
    self.key(.{ .key_code = 11, .action = .press, .mods = KeyEvent.Mods.alt, .unshifted_codepoint = 'b', .text = "b", .text_len = 1, .option_as_alt = true });
    const character = "∫";
    self.key(.{ .key_code = 11, .action = .press, .mods = KeyEvent.Mods.alt, .unshifted_codepoint = 'b', .text = character, .text_len = character.len });
    try waitForText(self, "1b 62 e2 88 ab", &out);
}

test "paste sends safe text, and holds back text that could run a command" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read a; read b; echo \"got:$a/$b\"; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    try std.testing.expectEqual(PasteResult.pasted, self.paste("one", false));
    // A line break would press Enter, so it is rejected until the user agrees.
    try std.testing.expectEqual(PasteResult.rejected, self.paste("\ntwo\n", false));
    try std.testing.expectEqual(PasteResult.pasted, self.paste("\ntwo\n", true));
    try waitForText(self, "got:one/two", &out);
}

test "an empty paste reaches only a program that asked for bracketed paste (#627)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo ready; read _; printf '\\033[?2004h'; echo asked; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    // What reaches the program is echoed, the escape as ^[. Before it asks, that would be above "asked".
    try std.testing.expectEqual(PasteResult.pasted, self.paste("", false));
    self.write("\n");
    try waitForText(self, "asked", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "[200~") == null);

    try std.testing.expectEqual(PasteResult.pasted, self.paste("", false));
    try waitForText(self, "^[[200~^[[201~", &out);
}

test "a program that asks is told when the pane takes the keyboard and gives it up (#312)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo ready; read _; printf '\\033[?1004h'; echo asked; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    // Before the program asks, nothing is sent. A report would be echoed above "asked", the escape as ^[.
    self.reportFocus(true);
    self.write("\n");
    try waitForText(self, "asked", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "[I") == null);

    self.reportFocus(true);
    try waitForText(self, "[I", &out);
    self.reportFocus(false);
    try waitForText(self, "[O", &out);
}
