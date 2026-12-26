//! Only for one run (#698), taken out again: how many cells the library gives what Claude Code counts, and how fast it
//! reads text, with and without grapheme clusters.
const std = @import("std");
const vt = @import("ghostty");

/// What Claude Code 2.1.358 counts.
const counted = [_]struct { []const u8, u16 }{
    .{ "\u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}", 2 },
    .{ "\u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}\u{200d}\u{1f466}", 2 },
    .{ "\u{1f469}\u{1f3fd}\u{200d}\u{1f4bb}", 2 },
    .{ "\u{1f44d}\u{1f3fd}", 2 },
    .{ "\u{1f44d}", 2 },
    .{ "\u{261d}\u{1f3fd}", 2 },
    .{ "\u{270c}\u{1f3fd}", 2 },
    .{ "\u{1f1ef}\u{1f1f5}", 2 },
    .{ "\u{1f1ef}", 2 },
    .{ "\u{1f3f3}\u{fe0f}\u{200d}\u{1f308}", 2 },
    .{ "\u{1f3f4}\u{e0067}\u{e0062}\u{e0065}\u{e006e}\u{e0067}\u{e007f}", 2 },
    .{ "\u{26a0}\u{fe0f}", 2 },
    .{ "\u{26a0}", 1 },
    .{ "\u{26a0}\u{fe0e}", 1 },
    .{ "\u{2764}\u{fe0f}", 2 },
    .{ "\u{2764}", 1 },
    .{ "\u{2764}\u{fe0f}\u{200d}\u{1f525}", 2 },
    .{ "\u{31}\u{fe0f}\u{20e3}", 2 },
    .{ "\u{23}\u{fe0f}\u{20e3}", 2 },
    .{ "\u{260e}\u{fe0f}", 2 },
    .{ "\u{a9}\u{fe0f}", 2 },
    .{ "\u{a9}", 1 },
    .{ "\u{2714}\u{fe0f}", 2 },
    .{ "\u{2714}", 1 },
    .{ "\u{23fa}", 1 },
    .{ "\u{23fa}\u{fe0f}", 2 },
    .{ "\u{2733}", 1 },
    .{ "\u{2733}\u{fe0f}", 2 },
    .{ "\u{25b6}\u{fe0f}", 2 },
    .{ "\u{2194}\u{fe0f}", 2 },
    .{ "\u{3297}\u{fe0f}", 2 },
    .{ "\u{3297}", 2 },
    .{ "\u{3030}\u{fe0f}", 2 },
    .{ "\u{2705}", 2 },
    .{ "\u{2705}\u{fe0e}", 2 },
    .{ "\u{2b50}\u{fe0f}", 2 },
    .{ "\u{304b}\u{3099}", 2 },
    .{ "\u{30ab}\u{309a}", 2 },
    .{ "\u{ff76}\u{ff9e}", 2 },
    .{ "\u{ff8a}\u{ff9f}", 2 },
    .{ "\u{65}\u{301}", 1 },
    .{ "\u{1112}\u{1161}\u{11ab}", 2 },
    .{ "\u{d55c}", 2 },
    .{ "\u{e01}\u{e33}", 2 },
    .{ "\u{e01}\u{e47}", 1 },
    .{ "\u{915}\u{94d}\u{937}\u{93f}", 3 },
    .{ "\u{ba8}\u{bbf}", 2 },
    .{ "\u{2460}", 1 },
    .{ "\u{3b1}", 1 },
    .{ "\u{2500}", 1 },
    .{ "\u{2026}", 1 },
    .{ "\u{2764}\u{200d}", 2 },
    .{ "\u{61}\u{200d}\u{62}", 2 },
    .{ "\u{845b}\u{e0100}", 2 },
};

fn terminalWith(clusters: bool) !vt.GhosttyTerminal {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 100, 40));
    const config: vt.GhosttyTerminalModeConfig = .{ .mode = vt.GHOSTTY_MODE_GRAPHEME_CLUSTER, .value = clusters };
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &config));
    return terminal;
}

test "facts: cells" {
    const plain = try terminalWith(false);
    defer vt.ghostty_terminal_free(plain);
    const clustered = try terminalWith(true);
    defer vt.ghostty_terminal_free(clustered);
    for (counted) |row| {
        var x: [2]u16 = undefined;
        for ([_]vt.GhosttyTerminal{ plain, clustered }, &x) |terminal, *at| {
            vt.ghostty_terminal_vt_write(terminal, "\r", 1);
            vt.ghostty_terminal_vt_write(terminal, row[0].ptr, row[0].len);
            _ = vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_CURSOR_X, at);
        }
        std.debug.print("FACT {s} claude {d} off {d} on {d}{s}\n", .{ row[0], row[1], x[0], x[1], if (row[1] != x[1]) " DIFFERS" else "" });
    }
}

extern "c" fn clock_gettime_nsec_np(clock: c_int) u64;

test "facts: speed" {
    const megabytes = 8;
    const rounds = 7;
    for ([_][]const u8{
        "The quick brown fox jumps over the lazy dog, 0123456789 times, and then goes on for the rest of this line.\r\n",
        "変換している日本語の文章を、端末にたくさん流したときの速さを測るための行です。カタカナとABCも少し混ぜる。\r\n",
        "✅ 直しました ❌ 失敗 🟢 🔴 🚀 🎉 🐛 👍🏽 👨\u{200d}👩\u{200d}👧 ⚠\u{fe0f} the rest of the line is text\r\n",
    }) |line| {
        var block: std.ArrayList(u8) = .empty;
        defer block.deinit(std.heap.c_allocator);
        while (block.items.len < 1 << 16) try block.appendSlice(std.heap.c_allocator, line);
        for (0..rounds) |_| for ([_]bool{ false, true }) |clusters| {
            const terminal = try terminalWith(clusters);
            defer vt.ghostty_terminal_free(terminal);
            const start = clock_gettime_nsec_np(8);
            var written: usize = 0;
            while (written < megabytes * 1_000_000) : (written += block.items.len) vt.ghostty_terminal_vt_write(terminal, block.items.ptr, block.items.len);
            const seconds = @as(f64, @floatFromInt(clock_gettime_nsec_np(8) - start)) / 1e9;
            std.debug.print("FACT speed {s} clusters {}: {d:.1} MB/s\n", .{ line[0..12], clusters, @as(f64, @floatFromInt(written)) / 1e6 / seconds });
        };
    }
}
