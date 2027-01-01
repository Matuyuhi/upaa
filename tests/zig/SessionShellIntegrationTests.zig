//! zsh and fish with upaa's startup files (Resources/shell-integration).
const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Session = @import("core").Session;
const waitForText = @import("waitForText.zig").waitForText;
const waitForPrograms = @import("waitForPrograms.zig").waitForPrograms;
const HeardCommands = @import("HeardCommands.zig");
const lockedScrollbar = @import("lockedScrollbar.zig").lockedScrollbar;

/// Skips the test where the shell it needs is not installed (CI installs it).
fn skipUnless(check: [*:0]const u8) !void {
    if (c.system(check) != 0) return error.SkipZigTest;
}

/// Starts a shell with the test prompt (in tests/), runs a command, changes the width a few times, and checks whether
/// more prompts are on screen than before the changes, and that the command's output is still there. The shell is
/// waited for until it has redrawn the prompt for each width. The screen is printed when the check fails.
fn expectPromptsLeftByResizes(command: [*:0]const u8, left: bool) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);

    // From the second prompt on, the marks come from PS1, which is how they are drawn again on each redraw. The first
    // prompt stays above, as an earlier prompt does, and is rewrapped like any other line. (A clear would leave it in
    // the scrollback, where a resize can bring it back.) The output is computed, so the typed command is not taken for
    // it, in a way both shells read alike.
    self.write("printf 'done-%s\\n' 42\n");
    try waitForText(self, "done-42", &out);
    var tries: usize = 0;
    while (try countPrompts(self, &out) < 2) : (tries += 1) {
        if (tries == 500) return error.Timeout;
        _ = c.usleep(10 * 1000);
    }

    // The last width is not 80, where the first prompt alone would match waitForPrompt.
    for ([_]u16{ 50, 70, 40, 60 }) |cols| {
        self.resize(.{ .cols = cols, .rows = 24 }, 8, 16);
        try waitForPrompt(self, cols, &out);
    }
    // Runs once the shell has drawn all it had to. The cat in its place draws no prompt after it.
    self.write("printf 'drawn-%s\\n' 42; exec cat\n");
    try waitForText(self, "drawn-42", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    const screen = out[0..@min(n, out.len)];
    if ((std.mem.count(u8, screen, "left") > 2) != left or std.mem.indexOf(u8, screen, "done-42") == null) {
        std.debug.print("{s}\n", .{screen});
        return error.TestUnexpectedResult;
    }
}

fn countPrompts(self: *Session, out: []u8) !usize {
    const n = self.plainText(out) orelse return error.FormatFailed;
    return std.mem.count(u8, out[0..@min(n, out.len)], "left");
}

/// Waits until the shell has drawn the test prompt's first line for this width: "left", dashes, "right", one column short.
fn waitForPrompt(self: *Session, cols: u16, out: []u8) !void {
    var line: [256]u8 = undefined;
    const dashes = cols - 10;
    @memcpy(line[0..4], "left");
    @memset(line[4..][0..dashes], '-');
    @memcpy(line[4 + dashes ..][0..5], "right");
    try waitForText(self, line[0 .. dashes + 9], out);
}

/// Types claude in the shell and waits for what the stand-in for it prints.
fn expectClaudePrints(command: [*:0]const u8, printed: []const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    self.write("claude\n");
    try waitForText(self, printed, &out);
}

test "a zsh prompt that fills the width is drawn once after the width changes, as upaa's startup files mark it (#59)" {
    // Without the marks the terminal rewraps the old prompt and zsh redraws below what is left of it. Checking that
    // shows the test reproduces the bug.
    try expectPromptsLeftByResizes("ZDOTDIR=\"$PWD/tests/zsh\" exec zsh -i", true);
    try expectPromptsLeftByResizes(
        "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i",
        false,
    );
}

test "a fish prompt that fills the width is drawn once after the width changes, as upaa's startup file marks it (#69)" {
    // fish reads tests/fish/config.fish.
    try skipUnless("command -v fish >/dev/null");
    try expectPromptsLeftByResizes("XDG_CONFIG_HOME=\"$PWD/tests\" exec fish -i", true);
    try expectPromptsLeftByResizes(
        "XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i",
        false,
    );
}

test "zsh with upaa's startup files reports its jobs, but not the ones it disowned" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    try waitForPrograms(self, "");
    // Themes start their daemons this way, as powerlevel10k does gitstatusd. It stays on the terminal, but is no job.
    self.write("sleep 3 &!; echo disowned-$((1+1))\n");
    try waitForText(self, "disowned-2", &out);
    self.write("sleep 30 &\n");
    try waitForPrograms(self, "\n");
    self.write("kill %1; wait\n");
    try waitForPrograms(self, "");
    // A job that ends at the prompt is no longer counted, though no new prompt reports it (#129).
    self.write("sleep 1 &\n");
    try waitForPrograms(self, "\n");
    try waitForPrograms(self, "");
    // A shell that replaces zsh keeps its pid and does not report, so the terminal's processes stand for its jobs (#94).
    self.write("sleep 30 &\n");
    try waitForPrograms(self, "\n");
    self.write("exec /bin/sh\n");
    try waitForPrograms(self, "sleep\n");
}

test "fish with upaa's startup file reports its jobs, but not the ones it disowned" {
    try skipUnless("command -v fish >/dev/null");
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    try waitForPrograms(self, "");
    self.write("sleep 3 & disown; echo disowned-(math 1+1)\n");
    try waitForText(self, "disowned-2", &out);
    self.write("sleep 30 &\n");
    try waitForPrograms(self, "\n");
    self.write("kill (jobs -p); wait\n");
    try waitForPrograms(self, "");
    // A job that ends at the prompt is no longer counted, though no new prompt reports it (#129).
    self.write("sleep 1 &\n");
    try waitForPrograms(self, "\n");
    try waitForPrograms(self, "");
    // fish will not exec while it has jobs, so this one is disowned, and found on the terminal after the exec.
    self.write("sleep 30 & disown\n");
    try waitForPrograms(self, "");
    self.write("exec /bin/sh\n");
    try waitForPrograms(self, "sleep\n");
}

const zsh = "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i";
const fish = "XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i";

/// Puts a stand-in for claude, a script with this line, first on the PATH.
fn standIn(comptime line: []const u8) []const u8 {
    return "d=$(mktemp -d) && printf '#!/bin/sh\\n%s\\n' '" ++ line ++ "' > \"$d/claude\" && " ++
        "chmod +x \"$d/claude\" && PATH=\"$d:$PATH\" ";
}

test "claude typed in zsh or fish with upaa's startup files gets upaa's Claude Code plugin (#255)" {
    // It prints its first argument and the name of its second.
    const claude = comptime standIn("echo \"got $1 ${2##*/}\"") ++ "UPAA_CLAUDE_PLUGIN=\"$PWD/Resources/claude-plugin\" ";
    try expectClaudePrints(claude ++ zsh, "got --plugin-dir claude-plugin");
    try skipUnless("command -v fish >/dev/null");
    try expectClaudePrints(claude ++ fish, "got --plugin-dir claude-plugin");
}

test "claude typed in zsh or fish does not speed up its scrolling, unless the user's settings say (#568)" {
    // It prints each argument on a line, a path as its last part. The settings it would read are in its folder, not the
    // user's.
    const claude = comptime standIn("echo got; for a; do echo \"${a##*/}\"; done; echo end") ++
        "CLAUDE_CONFIG_DIR=\"$d\" UPAA_CLAUDE_PLUGIN=\"$PWD/Resources/claude-plugin\" ";
    const plugin = "got\n--plugin-dir\nclaude-plugin\n";
    const settings = "--settings\n{\"wheelScrollAccelerationEnabled\":false}\n";
    const shells = [_][*:0]const u8{ claude ++ zsh, claude ++ fish };
    for (shells, 0..) |command, index| {
        if (index > 0) try skipUnless("command -v fish >/dev/null");
        const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
        defer self.destroy();
        var out: [8192]u8 = undefined;
        try waitForPrompt(self, 80, &out);
        self.write("claude\n");
        try waitForText(self, plugin ++ settings ++ "end", &out);
        // What the user typed comes last, so that a --settings of theirs is the one that counts.
        self.write("claude --settings mine 'a  b'\n");
        try waitForText(self, plugin ++ settings ++ "--settings\nmine\na  b\nend", &out);
        // The user's own settings decide, whichever way they set it.
        self.write("echo '{\"wheelScrollAccelerationEnabled\": true}' > $CLAUDE_CONFIG_DIR/settings.json\n");
        self.write("claude 'a  b'\n");
        try waitForText(self, plugin ++ "a  b\nend", &out);
    }
}

test "an ssh that claude runs from zsh or fish asks through upaa, unless the user chose a way of their own (#540)" {
    const claude = comptime standIn("echo \"asks ${SSH_ASKPASS-none} ${SSH_ASKPASS_REQUIRE-none} ${GIT_TERMINAL_PROMPT-none} $#\"") ++
        "UPAA_ASKPASS=/bin/ls ";
    const mine = "SSH_ASKPASS=/bin/cat ";
    try expectClaudePrints(claude ++ zsh, "asks /bin/ls force 0 0");
    try expectClaudePrints(claude ++ "GIT_TERMINAL_PROMPT=1 " ++ zsh, "asks /bin/ls force 1 0");
    try expectClaudePrints(claude ++ mine ++ zsh, "asks /bin/cat none none 0");
    try expectClaudePrints(claude ++ "SSH_ASKPASS_REQUIRE=never " ++ zsh, "asks none never none 0");
    try skipUnless("command -v fish >/dev/null");
    try expectClaudePrints(claude ++ fish, "asks /bin/ls force 0 0");
    try expectClaudePrints(claude ++ "GIT_TERMINAL_PROMPT=1 " ++ fish, "asks /bin/ls force 1 0");
    try expectClaudePrints(claude ++ mine ++ fish, "asks /bin/cat none none 0");
    try expectClaudePrints(claude ++ "SSH_ASKPASS_REQUIRE=never " ++ fish, "asks none never none 0");
}

test "an ssh typed in zsh or fish itself asks in the terminal, also after claude ran (#540)" {
    const claude = comptime standIn("echo ran") ++ "UPAA_ASKPASS=/bin/ls ";
    const shells = [_][*:0]const u8{ claude ++ zsh, claude ++ fish };
    for (shells, 0..) |command, index| {
        if (index > 0) try skipUnless("command -v fish >/dev/null");
        const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
        defer self.destroy();
        var out: [8192]u8 = undefined;
        try waitForPrompt(self, 80, &out);
        self.write("claude; /bin/sh -c 'echo \"mine ${SSH_ASKPASS-none} ${SSH_ASKPASS_REQUIRE-none} ${GIT_TERMINAL_PROMPT-none}\"'\n");
        try waitForText(self, "mine none none none", &out);
    }
}

test "the view moves up by prompts that upaa's zsh startup files mark (#265)" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    // Enough output to push the command's prompt into the scrollback. The shell computes the last line, so that it
    // is told apart from the echo of the command, which shows before the output.
    self.write("seq 1 100; echo seq-done-$((40+2))\n");
    try waitForText(self, "seq-done-42", &out);

    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT, .value = .{ .delta_prompt = -2 } });
    const bar = lockedScrollbar(self);
    try std.testing.expect(bar.offset < bar.total - bar.len);
}

/// Runs commands in a shell with the test prompt, and checks what upaa hears of them, and that they do not get the key.
/// unread is what it hears of a line that the shell cannot read.
fn expectCommandsHeard(command: [*:0]const u8, comptime unread: []const u8) !void {
    var heard: HeardCommands = .{};
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command, .callbacks = heard.callbacks() });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    // An empty line is no command. The backslashes would end the report early if the shell read them.
    self.write("\nsh -c 'exit 3' 日本 '\\a\\033'\n");
    const first = "started\n3 sh -c 'exit 3' 日本 '\\a\\033'\n";
    try heard.waitFor(self, first);
    self.write("sh -c 'echo \"key-${UPAA_REPORT_KEY:-none}\"'\n");
    try waitForText(self, "key-none", &out);
    const second = first ++ "started\n0 sh -c 'echo \"key-${UPAA_REPORT_KEY:-none}\"'\n";
    try heard.waitFor(self, second);
    // Ctrl-Z does not end a command. The shell computes the text, so its echo of the line does not pass for it.
    self.write("sh -c 'echo up-$((40+2)); exec sleep 30'\n");
    try waitForText(self, "up-42", &out);
    self.write("\x1a");
    try waitForPrograms(self, "\n");
    self.write("true\n");
    const third = second ++ "started\nstarted\n0 true\n";
    try heard.waitFor(self, third);
    self.write("echo )\n");
    try heard.waitFor(self, third ++ unread);
}

test "zsh and fish with upaa's startup files report each command's end, and keep the key to themselves" {
    try expectCommandsHeard("UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i", "1 \n");
    try skipUnless("command -v fish >/dev/null");
    try expectCommandsHeard("XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i", "started\n127 \n");
}

/// Runs a command in a shell whose ssh agent is another than upaa's own, and checks that upaa hears which.
fn expectAgentHeard(command: [*:0]const u8) !void {
    var heard: HeardCommands = .{};
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command, .callbacks = heard.callbacks() });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    self.write("export SSH_AUTH_SOCK='/tmp/an agent'\n");
    try heard.waitFor(self, "started\n0 export SSH_AUTH_SOCK='/tmp/an agent'\n");
    self.write("true\n");
    try heard.waitFor(self, "started\n0 export SSH_AUTH_SOCK='/tmp/an agent'\nstarted\n0 true\n");
    try std.testing.expectEqualStrings("/tmp/an agent", out[0..self.sshAgent(&out)]);
}

test "zsh and fish with upaa's startup files report the agent that an ssh asks for keys (#806)" {
    try expectAgentHeard("UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i");
    try skipUnless("command -v fish >/dev/null");
    try expectAgentHeard("XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i");
}

/// A program that asks for the mouse's movements and the focus, says so, and goes on with rest. Its line has %s where what it
/// says has 1, so that the echo of the line does not pass for it.
fn asking(comptime rest: []const u8) []const u8 {
    return "sh -c 'printf \"\\033[?1003h\\033[?1006h\\033[?1004hasks-%s\\n\" 1; " ++ rest ++ "'\n";
}

/// Runs a command that only prints name-1, so that what the shell writes before its prompt has come by then, and checks
/// whether the program that asked still gets the mouse and the focus.
fn expectReports(self: *Session, on: bool, comptime name: []const u8) !void {
    var out: [8192]u8 = undefined;
    self.write("printf '" ++ name ++ "-%s\\n' 1\n");
    try waitForText(self, name ++ "-1", &out);
    try std.testing.expectEqual(on, self.wantsMouse());
    self.lock();
    defer self.unlock();
    try std.testing.expectEqual(on, self.mode(vt.GHOSTTY_MODE_FOCUS_EVENT));
}

fn expectReportsOffAfterTheirProgram(command: [*:0]const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    // Killed, and with ssh's exit code for a connection that broke.
    self.write(comptime asking("read _; kill -9 $$"));
    try waitForText(self, "asks-1", &out);
    try std.testing.expect(self.wantsMouse());
    self.write("\n");
    try expectReports(self, false, "killed");
    self.write(comptime asking("exit 255"));
    try expectReports(self, false, "cut");
}

test "zsh and fish with upaa's startup files turn off the mouse and focus reports that a program left on (#634)" {
    try expectReportsOffAfterTheirProgram(zsh);
    try skipUnless("command -v fish >/dev/null");
    try expectReportsOffAfterTheirProgram(fish);
}

/// inner starts the same shell inside the program, as in tmux or on the far side of ssh.
fn expectReportsKeptForTheirProgram(command: [*:0]const u8, comptime inner: []const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    self.write(comptime asking(inner ++ "; echo left-$((1))"));
    // The prompt of the shell inside, which then reads the next line rather than the one around it.
    try waitForText(self, "asks-1\nleft--", &out);
    try expectReports(self, true, "inside");
    try expectReports(self, true, "inside-again");
    self.write("exit\n");
    try waitForText(self, "left-1", &out);
    try expectReports(self, false, "outside");
    // Stopped, as by Ctrl-Z, while other commands run, and going on.
    self.write(comptime asking("kill -STOP $$; echo back-$((1)); read _"));
    try expectReports(self, true, "stopped");
    try expectReports(self, true, "stopped-again");
    self.write("fg\n");
    try waitForText(self, "back-1", &out);
    self.write("\n");
    try expectReports(self, false, "over");
}

test "zsh and fish leave the mouse and focus reports to a program that is stopped or runs a shell (#634)" {
    try expectReportsKeptForTheirProgram(zsh, "zsh -i");
    try skipUnless("command -v fish >/dev/null");
    try expectReportsKeptForTheirProgram(fish, "fish -i");
}

/// The test prompt's first line, 80 columns wide.
const prompt = "left" ++ @as([70]u8, @splat('-')) ++ "right\n";

/// Runs a full-screen program that is killed, and one after it, and checks that the second finds the terminal as the first did,
/// and the prompt between them right below the first one's line, with the lines above it still there.
fn expectTerminalAsBeforeAKill(command: [*:0]const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    // Enough lines to have the prompt at the bottom, with some in the scrollback.
    self.write("seq 1 30\n");
    try waitForText(self, "\n30\nleft--", &out);
    // It turns on keys on both screens, as each has its own.
    self.write("sh -c 'printf \"\\033[>5u\\033[?1049h\\033[?25l\\033[>5u\\033[2;5r\"; kill -9 $$'\n");
    try waitForText(self, "\n30\n" ++ prompt ++ "> sh -c 'printf \"\\033[>5u\\033[?1049h\\033[?25l\\033[>5u\\033[2;5r\"; kill -9 $$'\nleft--", &out);
    // The whole screen scrolls again.
    self.write("seq 31 60\n");
    try waitForText(self, "\n51\n52\n53\n54\n55\n56\n57\n58\n59\n60\nleft--", &out);
    self.write("sh -c 'echo next-$((1)); read _'\n");
    try waitForText(self, "\nnext-1", &out);
    try expectPlainTerminal(self, vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY);
    // The keys that the next full-screen program gets.
    self.write("\n");
    self.write("sh -c 'printf \"\\033[?1049hfull-%s\" 1; read _'\n");
    try waitForText(self, "full-1", &out);
    try expectPlainTerminal(self, vt.GHOSTTY_TERMINAL_SCREEN_ALTERNATE);
    self.write("\n");
    // A program that uses the main screen, as Claude Code can.
    self.write("sh -c 'printf \"\\033[?25l\\033[>5u\"; kill -9 $$'\n");
    self.write("sh -c 'echo last-$((1)); read _'\n");
    try waitForText(self, "\nlast-1", &out);
    try expectPlainTerminal(self, vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY);
}

/// Checks that the screen is the one given, with the cursor showing and no keys of the Kitty protocol.
fn expectPlainTerminal(self: *Session, screen: vt.GhosttyTerminalScreen) !void {
    self.lock();
    defer self.unlock();
    try std.testing.expectEqual(screen, self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN));
    try std.testing.expect(self.get(bool, vt.GHOSTTY_TERMINAL_DATA_CURSOR_VISIBLE));
    try std.testing.expectEqual(0, self.get(vt.GhosttyKittyKeyFlags, vt.GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS));
}

test "zsh and fish go back from the screen, the hidden cursor and the keys of a program that was killed (#637)" {
    try expectTerminalAsBeforeAKill(zsh);
    try skipUnless("command -v fish >/dev/null");
    try expectTerminalAsBeforeAKill(fish);
}

/// mark is what the shell shows after output that does not end its line.
fn expectNothingMovedByCommands(command: [*:0]const u8, comptime mark: []const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    self.write("seq 1 30\n");
    try waitForText(self, "\n30\nleft--", &out);
    // Output that does not end its line, and a full-screen program that leaves by itself.
    self.write("printf 'open-%s' 1\n");
    try waitForText(self, "\n30\n" ++ prompt ++ "> printf 'open-%s' 1\nopen-1" ++ mark ++ "\nleft--", &out);
    self.write("sh -c 'printf \"\\033[?1049hin-%s\\033[?1049l\" 1'\n");
    try waitForText(self, "in-%s\\033[?1049l\" 1'\nleft--", &out);
    // Text selected while a command runs stays selected when it ends.
    self.write("sh -c 'echo runs-$((1)); read _'\n");
    try waitForText(self, "\nruns-1", &out);
    self.selectAll();
    self.write("\n");
    try waitForText(self, "\nruns-1\n\nleft--", &out);
    try std.testing.expect(self.hasSelection());
}

test "zsh and fish leave the lines, the cursor and the selection as a command that ends by itself left them (#637)" {
    try expectNothingMovedByCommands(zsh, "%");
    try skipUnless("command -v fish >/dev/null");
    try expectNothingMovedByCommands(fish, "⏎");
}

/// mark is what the shell shows after output that does not end its line.
fn expectOutputFound(command: [*:0]const u8, comptime mark: []const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try waitForPrompt(self, 80, &out);
    for ([_]struct { typed: []const u8, shown: []const u8, printed: []const u8 }{
        .{ .typed = "printf 'one-%s\\ntwo' 1", .shown = "\none-1\ntwo" ++ mark ++ "\nleft--", .printed = "one-1\ntwo" },
        .{ .typed = "seq 1 40", .shown = "\n40\nleft--", .printed = "1\n2\n3\n" },
    }) |case| {
        self.write(case.typed);
        self.write("\n");
        try waitForText(self, case.shown, &out);
        const output = self.lastOutput() orelse return error.NoOutput;
        try std.testing.expectEqualStrings(case.typed, out[0..self.outputCommand(output.id, &out)]);
        try std.testing.expectStringStartsWith(out[0..self.outputText(output.id, &out)], case.printed);
    }
    try std.testing.expectEqual(40, (self.lastOutput() orelse return error.NoOutput).rows);
    // While it runs (#809).
    const typed = "sh -c 'echo runs-$((1)); read _'";
    self.write(typed ++ "\n");
    try waitForText(self, "\nruns-1", &out);
    const output = self.outputSoFar() orelse return error.NoOutput;
    try std.testing.expectEqualStrings(typed, out[0..self.outputCommand(output.id, &out)]);
    try std.testing.expectEqualStrings("runs-1", std.mem.trim(u8, out[0..self.outputText(output.id, &out)], "\n"));
}

test "what the last command printed in zsh and fish is found, without the prompt around it (#702)" {
    try expectOutputFound(zsh, "%");
    try skipUnless("command -v fish >/dev/null");
    try expectOutputFound(fish, "⏎");
}
