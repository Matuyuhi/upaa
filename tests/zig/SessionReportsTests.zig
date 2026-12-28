//! What a program tells the app, and the answers to what it asks.
const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Session = @import("core").Session;
const Config = @import("core").Config;
const waitForText = @import("waitForText.zig").waitForText;
const Progress = Session.Progress;
const Status = Session.Status;
const Need = Session.Need;
const PasteResult = Session.PasteResult;
const onClipboardRead = Session.onClipboardRead;
const xtversion = Session.xtversion;

test "a bell the program rings reaches on_bell (#270)" {
    const Count = struct {
        fn ring(userdata: ?*anyopaque) callconv(.c) void {
            const rings: *std.atomic.Value(u32) = @ptrCast(@alignCast(userdata.?));
            _ = rings.fetchAdd(1, .monotonic);
        }
    };
    var rings: std.atomic.Value(u32) = .init(0);
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "printf '\\007bell-sent'; read _",
        .callbacks = .{ .userdata = &rings, .on_bell = &Count.ring },
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "bell-sent", &out);
    try std.testing.expectEqual(@as(u32, 1), rings.load(.monotonic));
}

test "text a program copies with OSC 52 reaches on_copy, whichever clipboard it names (#304, #318)" {
    const Copied = struct {
        text: [32]u8 = undefined,
        len: usize = 0,

        fn copy(userdata: ?*anyopaque, text: [*]const u8, len: usize) callconv(.c) void {
            const copied: *@This() = @ptrCast(@alignCast(userdata.?));
            @memcpy(copied.text[copied.len..][0..len], text[0..len]);
            copied.text[copied.len + len] = '\n';
            copied.len += len + 1;
        }
    };
    var copied: Copied = .{};
    // "hello" for the clipboard, "primary" for the primary selection (as Neovim's "*y sends it), "tmux" for no place
    // named (as tmux sends it), nothing, and an order to clear.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "printf '\\033]52;c;aGVsbG8=\\007\\033]52;p;cHJpbWFyeQ==\\007\\033]52;;dG11eA==\\007\\033]52;c;\\007\\033]52;c;!\\007copy-sent'; read _",
        .callbacks = .{ .userdata = &copied, .on_copy = &Copied.copy },
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // on_copy runs with the lock that reading the screen takes, and before the text after it is drawn.
    try waitForText(self, "copy-sent", &out);
    try std.testing.expectEqualStrings("hello\nprimary\ntmux\n", copied.text[0..copied.len]);
}

test "a program reads the clipboard when the user lets it, one read at a time (#318)" {
    const Asked = struct {
        times: usize = 0,

        fn ask(userdata: ?*anyopaque) callconv(.c) void {
            const asked: *@This() = @ptrCast(@alignCast(userdata.?));
            asked.times += 1;
        }
    };
    var asked: Asked = .{};
    // cat reads nothing until a line ends, so the answers show only as the terminal echoes them.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "echo ready; cat",
        .callbacks = .{ .userdata = &asked, .on_clipboard_read = &Asked.ask },
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);

    // The clipboard is asked for (as Neovim's "+p does), then the primary one before the user has answered: only
    // the second read is answered, with nothing.
    self.feed("\x1b]52;c;?\x07\x1b]52;p;?\x07");
    try waitForText(self, "]52;p;", &out);
    try std.testing.expectEqual(@as(usize, 1), asked.times);
    try std.testing.expect(std.mem.indexOf(u8, out[0..self.plainText(&out).?], "]52;c;") == null);

    // The user lets it read "hello".
    self.answerClipboardRead("hello");
    try waitForText(self, "]52;c;aGVsbG8=", &out);

    // The next read asks again; refused, it gets nothing.
    self.feed("\x1b]52;s;?\x07");
    try std.testing.expectEqual(@as(usize, 2), asked.times);
    self.answerClipboardRead(null);
    try waitForText(self, "]52;s;", &out);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, out[0..self.plainText(&out).?], "="));
}

test "a program that takes pastes as events fetches the pasted text without a question (#318)" {
    const Fetched = struct {
        var text: [16]u8 = undefined;
        var len: ?usize = null;

        fn reply(_: [*c]const vt.GhosttyClipboardRead, answer: [*c]const vt.GhosttyClipboardReadReply) callconv(.c) void {
            len = null;
            if (answer.*.result != vt.GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS) return;
            const data = answer.*.contents[0].data;
            @memcpy(text[0..data.len], data.ptr[0..data.len]);
            len = data.len;
        }
    };
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo ready; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "ready", &out);
    var fetch = std.mem.zeroes(vt.GhosttyClipboardRead);
    fetch.granted = true;
    fetch.reply = &Fetched.reply;

    // Nothing was pasted as an event: nothing to fetch.
    try std.testing.expectEqual(PasteResult.pasted, self.paste("typed", false));
    try waitForText(self, "typed", &out);
    self.lock();
    onClipboardRead(self.terminal, self, &fetch);
    self.unlock();
    try std.testing.expectEqual(@as(?usize, null), Fetched.len);

    // The program turns paste events on (mode 5522): a paste sends the event, not the text, which waits for the fetch.
    self.feed("\x1b[?5522h");
    try std.testing.expectEqual(PasteResult.pasted, self.paste("fetched", false));
    try waitForText(self, "]5522;", &out);
    try std.testing.expect(std.mem.indexOf(u8, out[0..self.plainText(&out).?], "fetched") == null);
    self.lock();
    onClipboardRead(self.terminal, self, &fetch);
    self.unlock();
    try std.testing.expectEqualStrings("fetched", Fetched.text[0..Fetched.len.?]);

    // Once fetched, the text is gone.
    self.lock();
    onClipboardRead(self.terminal, self, &fetch);
    self.unlock();
    try std.testing.expectEqual(@as(?usize, null), Fetched.len);
}

test "a program's notifications and progress reach on_notify and on_progress (#314)" {
    const Heard = struct {
        text: [64]u8 = undefined,
        len: usize = 0,

        fn add(heard: *@This(), comptime line: []const u8, args: anytype) void {
            heard.len += (std.fmt.bufPrint(heard.text[heard.len..], line, args) catch unreachable).len;
        }

        fn notify(userdata: ?*anyopaque, title_ptr: ?[*]const u8, title_len: usize, body_ptr: ?[*]const u8, body_len: usize) callconv(.c) void {
            const heard: *@This() = @ptrCast(@alignCast(userdata.?));
            heard.add("{s}|{s}\n", .{ if (title_ptr) |t| t[0..title_len] else "", if (body_ptr) |b| b[0..body_len] else "" });
        }

        fn progress(userdata: ?*anyopaque, state: Progress, percent: i8) callconv(.c) void {
            const heard: *@This() = @ptrCast(@alignCast(userdata.?));
            heard.add("{s} {d}\n", .{ @tagName(state), percent });
        }
    };
    var heard: Heard = .{};
    // A notification without a title (OSC 9) and one with (OSC 777), then progress at 62%, failed, and taken off.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "printf '\\033]9;hello\\007\\033]777;notify;Build;done\\007\\033]9;4;1;62\\007\\033]9;4;2\\007\\033]9;4;0\\007notes-sent'; read _",
        .callbacks = .{ .userdata = &heard, .on_notify = &Heard.notify, .on_progress = &Heard.progress },
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "notes-sent", &out);
    try std.testing.expectEqualStrings("|hello\nBuild|done\npercent 62\nfailed -1\nnone -1\n", heard.text[0..heard.len]);
}

test "a program's own status reaches on_status, and the shell's next prompt takes it off (#350)" {
    const Heard = struct {
        text: [256]u8 = undefined,
        len: usize = 0,

        fn status(userdata: ?*anyopaque, state: Status, need: Need, app_ptr: ?[*]const u8, app_len: usize, message_ptr: ?[*]const u8, message_len: usize) callconv(.c) void {
            const heard: *@This() = @ptrCast(@alignCast(userdata.?));
            const app = if (app_ptr) |a| a[0..app_len] else "";
            const message = if (message_ptr) |m| m[0..message_len] else "";
            heard.len += (std.fmt.bufPrint(heard.text[heard.len..], "{s} {s} {s} {s}\n", .{ @tagName(state), @tagName(need), app, message }) catch unreachable).len;
        }
    };
    var heard: Heard = .{};
    // Working, then waiting for a permission, with its line ("Apply?" in base64); a report on a part of the work (an
    // id), left out; a prompt, which takes the report off, and another, with nothing left to take off; done, then taken
    // off by the program, and a prompt.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "printf '\\033]7501;state=working:app=claude-code\\007\\033]7501;state=blocked:kind=permission:app=claude-code:msg=QXBwbHk/\\007\\033]7501;id=build:state=working\\007\\033]133;A\\007\\033]133;A\\007\\033]7501;state=done\\007\\033]7501;state=clear\\007\\033]133;A\\007status-sent'; read _",
        .callbacks = .{ .userdata = &heard, .on_status = &Heard.status },
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "status-sent", &out);
    try std.testing.expectEqualStrings("working unsaid claude-code \nblocked permission claude-code Apply?\nclear unsaid  \ndone unsaid  \nclear unsaid  \n", heard.text[0..heard.len]);
}

test "a program that asks whether the terminal takes status reports gets an answer (#350)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033]7501;?\\007'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The answer comes as input, which the terminal echoes with the escape as ^[.
    try waitForText(self, "]7501;?", &out);
}

test "a program that asks what the terminal is learns that it takes copies (#304)" {
    // Device attributes (CSI c), then the Ms capability (XTGETTCAP, "Ms" in hex), which Neovim 0.10 and 0.11 ask for.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[c\\033P+q4D73\\033\\\\'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[. Ms is OSC 52, in upper-case hex
    // ("\\E]52;%p1%s;%p2%s\\007"), which Neovim reads as its start, an escape and "]52".
    try waitForText(self, "[?62;22;52c", &out);
    try waitForText(self, "P1+r4D73=" ++ std.fmt.bytesToHex("\\E]52;%p1%s;%p2%s\\007", .upper), &out);
}

// Only for one run on a pull request (#736), taken out again: what Neovim hears when it asks whether curly underlines work.
test "look: DECRQSS after SGR 4:3" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[4:3m\\033P$qm\\033\\\\\\033[0m\\033[c'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "[?62;22;52c", &out);
    const n = @min(self.plainText(&out).?, out.len);
    std.debug.print("LOOK736 {s}\n", .{std.mem.trimEnd(u8, out[0..n], " \n")});
}

test "a program that asks learns that the terminal is upaa, and whether its colors are light or dark (#317)" {
    // The colors (CSI ? 996 n) and the terminal (XTVERSION, CSI > q), and the colors again after a line of input.
    // read -r, as the answer to XTVERSION ends in a backslash, which would join the next line to this one.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?996n\\033[>q'; read -r _; printf '\\033[?996n'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[.
    try waitForText(self, "P>|" ++ xtversion, &out);
    // The first question, from before the colors were set, got no answer by now, as the answers come in order. A
    // switch says nothing to a program that did not ask to hear of one, so the one report is the second answer.
    self.setColors(&Config{}, true);
    self.setColors(&Config{}, false);
    self.write("\n");
    try waitForText(self, "[?997;2n", &out);
    const n = @min(self.plainText(&out).?, out.len);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, out[0..n], "[?997;"));
}

test "a program that asked to hear of it learns of each switch between light and dark mode (#317)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?2031hasked'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "asked", &out);
    self.setColors(&Config{}, true);
    try waitForText(self, "[?997;1n", &out);
    // The same mode again, as when the config file is saved, is no switch.
    self.setColors(&Config{}, true);
    self.setColors(&Config{}, false);
    try waitForText(self, "[?997;2n", &out);
    const n = @min(self.plainText(&out).?, out.len);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, out[0..n], "[?997;"));
}

test "a program that asks how big the terminal is learns it, and hears of each resize once it asks to (#375)" {
    // The size in cells, of a cell and of the text area in pixels (CSI 18, 16 and 14 t), asked after the resize below,
    // then the in-band size reports (mode 2048), the first of which comes when they are turned on.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read -r _; printf '\\033[18t\\033[16t\\033[14t\\033[?2048h'; cat" });
    defer self.destroy();
    self.resize(.{ .cols = 100, .rows = 30 }, 8, 16);
    self.write("\n");
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[.
    try waitForText(self, "[8;30;100t", &out);
    try waitForText(self, "[6;16;8t", &out);
    try waitForText(self, "[4;480;800t", &out);
    try waitForText(self, "[48;30;100;480;800t", &out);
    self.resize(.{ .cols = 90, .rows = 20 }, 8, 16);
    try waitForText(self, "[48;20;90;320;720t", &out);
}

test "a program that asks whether the terminal shows Kitty images gets no answer, on either screen (#351)" {
    // A Kitty graphics query on the main screen and on the alternate screen, then device attributes (CSI c).
    const query = "\\033_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\\033\\\\";
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '" ++ query ++ "\\033[?1049h" ++ query ++ "\\033[c'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[. They come in order, so by the answer
    // to the last question an answer to either Kitty query would have come.
    try waitForText(self, "[?62;22;52c", &out);
    const n = @min(self.plainText(&out).?, out.len);
    try std.testing.expect(std.mem.indexOf(u8, out[0..n], "_Gi=") == null);
}

test "a title set by the program can be read back" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033]2;upaa-title\\007title-sent'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try waitForText(self, "title-sent", &out);
    var buf: [64]u8 = undefined;
    const n = self.title(&buf);
    try std.testing.expectEqualStrings("upaa-title", buf[0..n]);
}
