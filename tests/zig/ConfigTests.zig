//! Reading the config file: the settings, the lines that cannot be read, the keys, and the colors the terminal gets.
const std = @import("std");
const core = @import("core");
const vt = @import("ghostty");
const Config = core.Config;
const Problem = Config.Problem;
const Language = Config.Language;
const Appearance = Config.Appearance;
const OptionAsAlt = Config.OptionAsAlt;
const Trigger = Config.Trigger;
const Theme = Config.Theme;
const Mods = core.Session.KeyEvent.Mods;
const parse = Config.parse;
const rgbHex = Config.rgbHex;

test "defaults" {
    const config = parse("");
    const v = config.values();
    try std.testing.expectEqualStrings("Menlo", std.mem.span(v.font_family));
    try std.testing.expectEqual(@as(f64, 13), v.font_size);
    try std.testing.expectEqual(@as(f64, 0.99), v.background_opacity);
    try std.testing.expectEqual(@as(f64, 0.2), v.background_gradient);
    try std.testing.expectEqual(@as(u16, 80), v.window_width);
    try std.testing.expectEqual(@as(u16, 24), v.window_height);
    try std.testing.expect(v.mascot);
    try std.testing.expectEqual(@as(usize, 0), v.problem_count);
}

test "settings, and the lines that cannot be read" {
    const text =
        \\# comment
        \\font-family = "JetBrains Mono"
        \\font-size = 14.5
        \\background-opacity = 0.5
        \\background-gradient = 0
        \\window-width = 100
        \\window-height=30
        \\mascot = false
        \\
        \\background = #1e1e2e
        \\palette = 1 = #ff0000
        \\bogus = 1
        \\font-size = huge
    ;
    const config = parse(text);
    const v = config.values();
    try std.testing.expectEqualStrings("JetBrains Mono", std.mem.span(v.font_family));
    try std.testing.expectEqual(@as(f64, 14.5), v.font_size);
    try std.testing.expectEqual(@as(f64, 0.5), v.background_opacity);
    try std.testing.expectEqual(@as(f64, 0), v.background_gradient);
    try std.testing.expectEqual(@as(u16, 100), v.window_width);
    try std.testing.expectEqual(@as(u16, 30), v.window_height);
    try std.testing.expect(!v.mascot);
    try std.testing.expectEqual(vt.GhosttyColorRgb{ .r = 0x1e, .g = 0x1e, .b = 0x2e }, config.background.?);
    try std.testing.expectEqual(vt.GhosttyColorRgb{ .r = 0xff, .g = 0, .b = 0 }, config.palette[1].?);
    try std.testing.expect(config.palette[2] == null);
    try std.testing.expectEqualSlices(Problem, &.{
        .{ .line = 12, .key_start = @intCast(std.mem.indexOf(u8, text, "bogus").?), .key_len = 5, .kind = .unknown_key },
        .{ .line = 13, .key_start = @intCast(std.mem.lastIndexOf(u8, text, "font-size").?), .key_len = 9, .kind = .invalid_value },
    }, v.problems[0..v.problem_count]);

    const bad = parse("window-width = 3\nwindow-width = 120\nno equals sign");
    try std.testing.expectEqual(@as(u16, 120), bad.window_width);
    const b = bad.values();
    try std.testing.expectEqualSlices(Problem, &.{
        .{ .line = 1, .key_start = 0, .key_len = 12, .kind = .invalid_value },
        .{ .line = 3, .key_start = 0, .key_len = 0, .kind = .not_key_value },
    }, b.problems[0..b.problem_count]);

    // Lines past what fits are left out.
    var lines: [200]u8 = undefined;
    for (&lines, 0..) |*byte, i| byte.* = if (i % 2 == 0) 'x' else '\n';
    const many = parse(&lines);
    try std.testing.expectEqual(@as(usize, 32), many.values().problem_count);
    try std.testing.expectEqual(Problem{ .line = 32, .key_start = 0, .key_len = 0, .kind = .not_key_value }, many.problems[31]);
}

test "editor names an app, and the last line wins" {
    const none = parse("");
    try std.testing.expectEqualStrings("", std.mem.span(none.values().editor));
    const two = parse("editor = dev.zed.Zed\neditor = com.google.android.studio");
    try std.testing.expectEqualStrings("com.google.android.studio", std.mem.span(two.values().editor));
    const cleared = parse("editor = dev.zed.Zed\neditor =");
    try std.testing.expectEqualStrings("", std.mem.span(cleared.values().editor));
}

test "a switch keeps its default unless the file sets it, and a value it cannot read leaves it as it was" {
    const switches = [_]struct { key: []const u8, field: []const u8, default: bool, on: []const u8 = "true", off: []const u8 = "false", unread: []const u8 = "maybe" }{
        .{ .key = "auto-update", .field = "auto_update", .default = true, .on = "check", .off = "off", .unread = "download" },
        .{ .key = "remote-control", .field = "remote_control", .default = false },
        .{ .key = "claude", .field = "claude", .default = true },
        .{ .key = "claude-plugin", .field = "claude_plugin", .default = true },
        .{ .key = "claude-keep-awake", .field = "claude_keep_awake", .default = false },
        .{ .key = "claude-output-button", .field = "claude_output_button", .default = true },
        .{ .key = "mascot", .field = "mascot", .default = true },
        .{ .key = "mascot-chime", .field = "mascot_chime", .default = true },
        .{ .key = "notifications", .field = "notifications", .default = true },
        .{ .key = "notify-on-command-finish", .field = "notify_command_finish", .default = false, .on = "unfocused", .off = "never", .unread = "always" },
        .{ .key = "macos-auto-secure-input", .field = "auto_secure_input", .default = true },
        .{ .key = "ssh-key-warning", .field = "ssh_key_warning", .default = true },
        .{ .key = "changes-panel", .field = "changes_panel", .default = true },
        .{ .key = "links-panel", .field = "links_panel", .default = true },
        .{ .key = "usage-panel", .field = "usage_panel", .default = true },
        .{ .key = "tabs-by-project", .field = "tabs_by_project", .default = true },
    };
    const none = parse("");
    inline for (switches) |s| {
        errdefer std.debug.print("{s}\n", .{s.key});
        try std.testing.expectEqual(s.default, @field(none.values(), s.field));
        const other = s.key ++ " = " ++ (if (s.default) s.off else s.on);
        // Kept at the value that is not the default, so that going back to the default would show.
        const kept = parse(other ++ "\n" ++ s.key ++ " = " ++ s.unread);
        try std.testing.expectEqual(!s.default, @field(kept.values(), s.field));
        const problem = kept.problems[0];
        try std.testing.expectEqual(@as(u8, 1), kept.problem_count);
        try std.testing.expectEqual(Problem.Kind.invalid_value, problem.kind);
        try std.testing.expectEqual(@as(@TypeOf(problem.line), 2), problem.line);
        const back = parse(other ++ "\n" ++ s.key ++ " = " ++ (if (s.default) s.on else s.off));
        try std.testing.expectEqual(s.default, @field(back.values(), s.field));
        try std.testing.expectEqual(@as(u8, 0), back.problem_count);
    }
}

test "language and appearance follow the system unless the file names one" {
    try std.testing.expectEqual(Language.system, parse("").values().language);
    try std.testing.expectEqual(Appearance.system, parse("").values().appearance);
    const v = parse("language = ja\nappearance = dark").values();
    try std.testing.expectEqual(Language.ja, v.language);
    try std.testing.expectEqual(Appearance.dark, v.appearance);
    const bad = parse("language = fr\nappearance = auto");
    try std.testing.expectEqual(Language.system, bad.values().language);
    try std.testing.expectEqual(Appearance.system, bad.values().appearance);
    try std.testing.expectEqual(@as(u8, 2), bad.problem_count);
    try std.testing.expectEqual(Problem.Kind.invalid_value, bad.problems[1].kind);
}

test "Option types characters unless the file makes one or both of the keys Alt" {
    try std.testing.expectEqual(OptionAsAlt.false, parse("").values().option_as_alt);
    try std.testing.expectEqual(OptionAsAlt.true, parse("macos-option-as-alt = true").values().option_as_alt);
    try std.testing.expectEqual(OptionAsAlt.left, parse("macos-option-as-alt = left").values().option_as_alt);
    const bad = parse("macos-option-as-alt = right\nmacos-option-as-alt = both");
    try std.testing.expectEqual(OptionAsAlt.right, bad.values().option_as_alt);
    try std.testing.expectEqual(@as(usize, 1), bad.values().problem_count);
}

test "closed tabs are kept seven days unless the file says how many days, or none" {
    try std.testing.expectEqual(@as(u16, 7), parse("").values().closed_tab_days);
    try std.testing.expectEqual(@as(u16, 1), parse("closed-tab-retention = 1d").values().closed_tab_days);
    try std.testing.expectEqual(@as(u16, 0), parse("closed-tab-retention = none").values().closed_tab_days);
    const bad = parse("closed-tab-retention = 1d\nclosed-tab-retention = 1\nclosed-tab-retention = 0d\nclosed-tab-retention = 366d");
    try std.testing.expectEqual(@as(u16, 1), bad.values().closed_tab_days);
    try std.testing.expectEqual(@as(usize, 3), bad.values().problem_count);
}

test "each font-family line after the first adds a fallback, and an empty one starts again" {
    const two = parse(
        \\font-family = "JetBrains Mono"
        \\font-family = Symbols Nerd Font
    );
    try std.testing.expectEqualStrings("JetBrains Mono\nSymbols Nerd Font", std.mem.span(two.values().font_family));
    const again = parse("font-family = Menlo\nfont-family =\nfont-family = Monaco");
    try std.testing.expectEqualStrings("Monaco", std.mem.span(again.values().font_family));
    const cleared = parse("font-family = Monaco\nfont-family = \"\"");
    try std.testing.expectEqualStrings("Menlo", std.mem.span(cleared.values().font_family));
}

test "each link-trusted-domain line adds a domain, and an empty one clears the list" {
    try std.testing.expectEqualStrings("", std.mem.span(parse("").values().link_trusted_domains));
    const two = parse("link-trusted-domain = GitHub.com\nlink-trusted-domain = docs.example.dev");
    try std.testing.expectEqualStrings("github.com\ndocs.example.dev", std.mem.span(two.values().link_trusted_domains));
    const again = parse("link-trusted-domain = github.com\nlink-trusted-domain =\nlink-trusted-domain = notion.so");
    try std.testing.expectEqualStrings("notion.so", std.mem.span(again.values().link_trusted_domains));
    const bad = parse("link-trusted-domain = github.com\nlink-trusted-domain = https://example.com/");
    try std.testing.expectEqualStrings("github.com", std.mem.span(bad.values().link_trusted_domains));
    try std.testing.expectEqual(@as(u8, 1), bad.problem_count);
}

/// The first key bound to action.
fn firstKey(config: *const Config, action: []const u8) ?Trigger {
    for (config.keybinds[0..config.keybind_count]) |bind| {
        if (std.mem.eql(u8, std.mem.span(bind.action), action)) return .{ .key = bind.key, .mods = bind.mods };
    }
    return null;
}

test "keybind lines bind keys over the defaults, a later line for a key taking its place" {
    const cmd = Mods.super;
    const defaults = parse("");
    try std.testing.expectEqual(Trigger{ .key = 'd', .mods = cmd | Mods.shift }, firstKey(&defaults, "new_split:down").?);
    try std.testing.expectEqual(Trigger{ .key = 0xF700, .mods = cmd | Mods.alt }, firstKey(&defaults, "goto_split:up").?);

    const config = parse(
        \\keybind = cmd+b=new_tab
        \\keybind = cmd+t=unbind
        \\keybind = cmd+D=quit
        \\keybind = cmd+==reset_font_size
        \\keybind = "ctrl+opt+f20=toggle_usage_panel"
    );
    try std.testing.expectEqual(@as(u8, 0), config.problem_count);
    try std.testing.expectEqual(defaults.keybind_count, config.keybind_count);
    try std.testing.expectEqual(Trigger{ .key = 'b', .mods = cmd }, firstKey(&config, "new_tab").?);
    try std.testing.expect(firstKey(&config, "toggle_tab_bar") == null);
    try std.testing.expect(firstKey(&config, "new_split:down") == null);
    try std.testing.expectEqual(Trigger{ .key = 'q', .mods = cmd }, firstKey(&config, "quit").?);
    try std.testing.expectEqual(Trigger{ .key = '+', .mods = cmd }, firstKey(&config, "increase_font_size:1").?);
    const last = config.keybinds[config.keybind_count - 1];
    try std.testing.expectEqualStrings("toggle_usage_panel", std.mem.span(last.action));
    try std.testing.expectEqual(Trigger{ .key = 0xF717, .mods = Mods.ctrl | Mods.alt }, Trigger{ .key = last.key, .mods = last.mods });

    const cleared = parse("keybind = cmd+b=new_tab\nkeybind = clear\nkeybind = opt+up=goto_split:up");
    try std.testing.expectEqual(@as(usize, 1), cleared.values().keybind_count);
    try std.testing.expectEqual(Trigger{ .key = 0xF700, .mods = Mods.alt }, firstKey(&cleared, "goto_split:up").?);

    const bad = parse(
        \\keybind = cmd+b
        \\keybind = hyper+b=new_tab
        \\keybind = cmd+b=new_tabs
        \\keybind = cmd+bb=new_tab
        \\keybind = cmd+=new_tab
        \\keybind = cmd+f21=new_tab
    );
    try std.testing.expectEqual(@as(u8, 6), bad.problem_count);
    for (bad.problems[0..bad.problem_count]) |problem| try std.testing.expectEqual(Problem.Kind.invalid_value, problem.kind);
    try std.testing.expectEqual(Trigger{ .key = 'b', .mods = cmd }, firstKey(&bad, "toggle_tab_bar").?);
    try std.testing.expectEqual(defaults.keybind_count, bad.keybind_count);
}

test "colors reach the terminal" {
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 10, 3));
    defer vt.ghostty_terminal_free(terminal);
    const config = parse("foreground = #102030\nbackground = black\npalette = 4=#abcdef");
    config.applyColors(terminal, true);

    var rgb: vt.GhosttyColorRgb = undefined;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_FOREGROUND, &rgb));
    try std.testing.expectEqual(vt.GhosttyColorRgb{ .r = 0x10, .g = 0x20, .b = 0x30 }, rgb);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_BACKGROUND, &rgb));
    try std.testing.expectEqual(vt.GhosttyColorRgb{ .r = 0, .g = 0, .b = 0 }, rgb);
    var palette: [256]vt.GhosttyColorRgb = undefined;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_PALETTE, &palette));
    try std.testing.expectEqual(vt.GhosttyColorRgb{ .r = 0xab, .g = 0xcd, .b = 0xef }, palette[4]);
    try std.testing.expectEqual(Theme.dark.palette[1], palette[3]);

    // What the file does not name follows light or dark mode.
    parse("").applyColors(terminal, false);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_BACKGROUND, &rgb));
    try std.testing.expectEqual(Theme.light.background, rgb);
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_PALETTE, &palette));
    try std.testing.expectEqual(Theme.light.palette[2], palette[4]);
}

test "the colors read back are the ones the terminal gets" {
    const config = parse("background = black\npalette = 4=#abcdef");
    try std.testing.expect(config.values().custom_colors);
    try std.testing.expect(!parse("palette = 4=#abcdef").values().custom_colors);
    const dark = config.colors(true).?;
    try std.testing.expectEqual(rgbHex(Theme.dark.foreground), dark.foreground);
    try std.testing.expectEqual(@as(u32, 0), dark.background);
    try std.testing.expectEqual(@as(u32, 0xabcdef), dark.palette[4]);
    try std.testing.expectEqual(rgbHex(Theme.light.palette[0]), config.colors(false).?.palette[2]);
}
