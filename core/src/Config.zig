//! Settings from the config file. The Swift side reads the file and passes its text here.
//!
//! One setting per line, `key = value`. Empty lines and lines starting with `#` are ignored.
//! The keys and the color syntax are Ghostty's, so lines can be copied from a Ghostty config.
//! A line that cannot be read keeps the default, and is reported.
const Config = @This();

const std = @import("std");
const vt = @import("ghostty");
const Mods = @import("term/Session.zig").KeyEvent.Mods;

/// The font, then its fallbacks, one per line, as in Ghostty: each font-family line after the first adds a fallback,
/// and an empty one starts the list again. NUL-terminated. The last byte is never written.
font_family: [text_capacity]u8 = fixed("Menlo"),
/// Whether a font-family line has been read, so that the next one adds a fallback instead of replacing the default.
font_family_named: bool = false,
/// Points.
font_size: f64 = 13,
/// How much the window's ground (the default background color and the gradient under it) covers what is behind the
/// window (0 to 1), as Ghostty's key does. Cells with a color of their own and the text stay opaque. At 1 the ground
/// is the plain color, without the gradient. Just below 1 by default, so that the gradient shows as it did before this
/// key covered the whole window, while the desktop does not show.
background_opacity: f64 = 0.99,
/// How much of the gradient under the default background color shows through it (0 to 1), while background_opacity
/// is below 1; 0 is the plain color.
background_gradient: f64 = 0.2,
/// Cells.
window_width: u16 = 80,
window_height: u16 = 24,
/// Whether the axolotl is drawn behind the text.
mascot: bool = true,
/// Whether the axolotl tells the time on the hour in a bubble, with the tabs where Claude waits (#262).
mascot_chime: bool = true,
/// Whether a program's notification that arrives while upaa is behind other apps goes to macOS's notifications (#314).
notifications: bool = true,
/// Whether Secure Keyboard Entry turns on by itself while a program asks for a password (#374). Ghostty's key,
/// macos-auto-secure-input.
auto_secure_input: bool = true,
/// Whether the app opens the socket that the upaa command reaches it through from a pane (#65).
remote_control: bool = false,
/// Whether claude started in a pane loads upaa's Claude Code plugin, which tells it about the upaa command (#255).
claude_plugin: bool = true,
/// Whether the windows have the right panel's changes (changes-panel), its links (links-panel), and the AI tools' usage
/// (usage-panel), with their menu items, buttons and reads.
changes_panel: bool = true,
links_panel: bool = true,
usage_panel: bool = true,
/// Whether upaa works with Claude Code (claude = false turns it off, #287): reads what it does in the panes, has the
/// Claude tabs and sessions in its menus, and passes it the claude-plugin.
claude: bool = true,
/// Whether the Mac is kept from sleeping by itself while Claude Code works in a pane (#373); only while claude is on.
claude_keep_awake: bool = false,
/// Whether the app checks every hour for a newer release (auto-update = check), or not (off). Ghostty's key; upaa only
/// checks and tells, so Ghostty's download is not taken.
auto_update: bool = true,
/// How many days a closed tab's screen is kept on disk for File > Recent Tabs (closed-tab-retention = 7d); 0 keeps none
/// on disk (none), and the tabs are listed only until upaa quits.
closed_tab_days: u16 = 1,
/// The bundle identifier of the app the Changes panel opens files in (editor = dev.zed.Zed), NUL-terminated; empty is
/// the Mac's default app for the file. The last byte is never written.
editor: [text_capacity]u8 = @splat(0),
/// The domains whose links open without asking, subdomains included, one per line (link-trusted-domain, lowercase):
/// each line adds one, and an empty one clears the list. NUL-terminated. The last byte is never written.
link_trusted_domains: [trusted_capacity]u8 = @splat(0),
/// The language of the app's text, applied when upaa opens (language = system, en or ja).
language: Language = .system,
/// Light or dark mode for the app (appearance = system, light or dark). A background the file names still sets the
/// terminal windows' mode.
appearance: Appearance = .system,
/// Which Option keys type as Alt (macos-option-as-alt = false, true, left or right, Ghostty's key): a press of one sends
/// ESC and the key's text without Option, so Option-B is ESC b instead of ∫. false types the Option characters.
option_as_alt: OptionAsAlt = .false,
/// null takes design A3's color for light or dark mode (Theme).
foreground: ?vt.GhosttyColorRgb = null,
background: ?vt.GhosttyColorRgb = null,
palette: [256]?vt.GhosttyColorRgb = @splat(null),
/// The keys bound to actions: default_keybinds, then the keybind lines, each taking the place of its key's earlier
/// one. In order, so that an action's first key is the one its menu item shows.
keybinds: [keybind_capacity]Keybind = undefined,
keybind_count: u16 = 0,
/// The lines that could not be read, as many as fit. The Swift side words them, in the user's language.
problems: [32]Problem = undefined,
problem_count: u8 = 0,

/// A line that could not be read. Same layout as UpaaConfigProblem in Sources/CUpaaCore.
pub const Problem = extern struct {
    line: u32,
    /// Where the line's key is in the text passed to parse, in bytes. Empty for not_key_value.
    key_start: u32,
    key_len: u32,
    kind: Kind,

    pub const Kind = enum(u8) { not_key_value = 0, unknown_key = 1, invalid_value = 2 };
};

/// Same values as UPAA_LANGUAGE_* in Sources/CUpaaCore.
pub const Language = enum(u8) { system = 0, en = 1, ja = 2 };
/// Same values as UPAA_APPEARANCE_* in Sources/CUpaaCore.
pub const Appearance = enum(u8) { system = 0, light = 1, dark = 2 };
/// Same values as UPAA_OPTION_AS_ALT_* in Sources/CUpaaCore.
pub const OptionAsAlt = enum(u8) { false = 0, true = 1, left = 2, right = 3 };

/// What a keybind line can bind a key to: Ghostty's name where Ghostty has the same command. The Swift side names its
/// menu items with these (UpaaApp.makeMainMenu).
pub const Action = enum {
    open_config,
    toggle_secure_input,
    hide,
    hide_others,
    quit,
    new_window,
    new_tab,
    new_claude_tab,
    reopen_closed_tab,
    reopen_claude_sessions,
    open_past_claude_session,
    @"new_split:right",
    @"new_split:down",
    close_surface,
    close_tab,
    close_window,
    copy_to_clipboard,
    paste_from_clipboard,
    paste_from_selection,
    select_all,
    clear_screen,
    start_search,
    @"navigate_search:next",
    @"navigate_search:previous",
    search_selection,
    toggle_tab_bar,
    toggle_changes_panel,
    toggle_links_panel,
    toggle_usage_panel,
    @"jump_to_prompt:-1",
    @"jump_to_prompt:1",
    scroll_page_up,
    scroll_page_down,
    scroll_to_top,
    scroll_to_bottom,
    reset_font_size,
    @"increase_font_size:1",
    @"decrease_font_size:1",
    toggle_fullscreen,
    minimize,
    @"goto_split:previous",
    @"goto_split:next",
    @"goto_split:up",
    @"goto_split:down",
    @"goto_split:left",
    @"goto_split:right",
    toggle_split_zoom,
    equalize_splits,
    @"resize_split:up,10",
    @"resize_split:down,10",
    @"resize_split:left,10",
    @"resize_split:right,10",
    previous_tab,
    next_tab,
    @"goto_tab:1",
    @"goto_tab:2",
    @"goto_tab:3",
    @"goto_tab:4",
    @"goto_tab:5",
    @"goto_tab:6",
    @"goto_tab:7",
    @"goto_tab:8",
    last_tab,
};

/// A key bound to an action. Same layout as UpaaKeybind in Sources/CUpaaCore.
pub const Keybind = extern struct {
    /// The action's name (Action). Static.
    action: [*:0]const u8,
    /// A character, or AppKit's code for a key that has none (NSUpArrowFunctionKey and the like), so that the Swift
    /// side takes it as a menu item's key equivalent as it is. A letter is lowercase, with its Shift in mods.
    key: u32,
    /// Mods values added together.
    mods: u8,
};

/// What the Swift side reads. Same layout as UpaaConfigValues in Sources/CUpaaCore. The pointers live as long as the Config.
pub const Values = extern struct {
    font_family: [*:0]const u8,
    font_size: f64,
    background_opacity: f64,
    background_gradient: f64,
    window_width: u16,
    window_height: u16,
    mascot: bool,
    /// The lines that could not be read.
    problems: [*]const Problem,
    problem_count: usize,
    remote_control: bool,
    auto_update: bool,
    /// Whether the file names a foreground or a background, instead of following light and dark mode.
    custom_colors: bool,
    closed_tab_days: u16,
    editor: [*:0]const u8,
    language: Language,
    appearance: Appearance,
    /// The trusted domains, one per line.
    link_trusted_domains: [*:0]const u8,
    option_as_alt: OptionAsAlt,
    claude_plugin: bool,
    changes_panel: bool,
    links_panel: bool,
    usage_panel: bool,
    claude: bool,
    /// The keys bound to actions, an action's first key first.
    keybinds: [*]const Keybind,
    keybind_count: usize,
    mascot_chime: bool,
    notifications: bool,
    claude_keep_awake: bool,
    auto_secure_input: bool,
};

/// The colors applyColors gives a terminal, as 0xRRGGBB. Same layout as UpaaConfigColors in Sources/CUpaaCore.
pub const Colors = extern struct {
    foreground: u32,
    background: u32,
    palette: [256]u32,
};

pub fn parse(text: []const u8) Config {
    var config: Config = .{};
    for (default_keybinds) |line| config.keybind(line) catch unreachable;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var number: usize = 0;
    while (lines.next()) |raw| {
        number += 1;
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse {
            config.fail(number, .not_key_value, 0, 0);
            continue;
        };
        const key = std.mem.trim(u8, line[0..eq], " \t");
        const value = unquote(std.mem.trim(u8, line[eq + 1 ..], " \t"));
        config.set(key, value) catch |err| config.fail(number, switch (err) {
            error.UnknownKey => .unknown_key,
            error.InvalidValue => .invalid_value,
        }, @intFromPtr(key.ptr) - @intFromPtr(text.ptr), key.len);
    }
    return config;
}

pub fn values(config: *const Config) Values {
    return .{
        .font_family = config.font_family[0 .. config.font_family.len - 1 :0].ptr,
        .font_size = config.font_size,
        .background_opacity = config.background_opacity,
        .background_gradient = config.background_gradient,
        .window_width = config.window_width,
        .window_height = config.window_height,
        .mascot = config.mascot,
        .problems = &config.problems,
        .problem_count = config.problem_count,
        .remote_control = config.remote_control,
        .auto_update = config.auto_update,
        .custom_colors = config.foreground != null or config.background != null,
        .closed_tab_days = config.closed_tab_days,
        .editor = config.editor[0 .. config.editor.len - 1 :0].ptr,
        .language = config.language,
        .appearance = config.appearance,
        .link_trusted_domains = config.trustedDomains().ptr,
        .option_as_alt = config.option_as_alt,
        .claude_plugin = config.claude_plugin,
        .changes_panel = config.changes_panel,
        .links_panel = config.links_panel,
        .usage_panel = config.usage_panel,
        .claude = config.claude,
        .keybinds = &config.keybinds,
        .keybind_count = config.keybind_count,
        .mascot_chime = config.mascot_chime,
        .notifications = config.notifications,
        .claude_keep_awake = config.claude_keep_awake,
        .auto_secure_input = config.auto_secure_input,
    };
}

/// The trusted domains, one per line.
pub fn trustedDomains(config: *const Config) [:0]const u8 {
    return std.mem.sliceTo(config.link_trusted_domains[0 .. config.link_trusted_domains.len - 1 :0], 0);
}

/// Design A3's colors for light and dark mode, for what the file does not name.
const Theme = struct {
    foreground: vt.GhosttyColorRgb,
    background: vt.GhosttyColorRgb,
    /// Palette 2 to 5: green, yellow, blue, magenta. The others keep libghostty-vt's defaults.
    palette: [4]vt.GhosttyColorRgb,

    const light: Theme = .{
        .foreground = hex(0x1d1d1f),
        .background = hex(0xffffff),
        .palette = .{ hex(0x1a7f1a), hex(0x8a6a00), hex(0x0a49c9), hex(0x9b2393) },
    };
    const dark: Theme = .{
        .foreground = hex(0xf2f2f7),
        .background = hex(0x18181c),
        .palette = .{ hex(0x7ccf7c), hex(0xe5c07b), hex(0x6aa8ff), hex(0xd79be0) },
    };

    fn hex(value: u24) vt.GhosttyColorRgb {
        return .{ .r = @truncate(value >> 16), .g = @truncate(value >> 8), .b = @truncate(value) };
    }
};

/// The terminal's default background in light or dark mode.
pub fn defaultBackground(config: *const Config, dark: bool) vt.GhosttyColorRgb {
    return config.background orelse (if (dark) Theme.dark else Theme.light).background;
}

/// Sets the terminal's colors for light or dark mode: the file's, and the theme's where the file names none.
pub fn applyColors(config: *const Config, terminal: vt.GhosttyTerminal, dark: bool) void {
    const theme = if (dark) Theme.dark else Theme.light;
    const foreground = config.foreground orelse theme.foreground;
    const background = config.defaultBackground(dark);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background);

    var palette: [256]vt.GhosttyColorRgb = undefined;
    if (vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_PALETTE_DEFAULT, &palette) != vt.GHOSTTY_SUCCESS) return;
    @memcpy(palette[2..6], &theme.palette);
    for (config.palette, &palette) |entry, *slot| if (entry) |rgb| {
        slot.* = rgb;
    };
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, &palette);
}

/// The colors applyColors gives a terminal in light or dark mode, read back from one made for it. null when it cannot be
/// made.
pub fn colors(config: *const Config, dark: bool) ?Colors {
    var terminal: vt.GhosttyTerminal = null;
    if (vt.ghostty_terminal_new(null, &terminal, 1, 1) != vt.GHOSTTY_SUCCESS) return null;
    defer vt.ghostty_terminal_free(terminal);
    config.applyColors(terminal, dark);
    var foreground: vt.GhosttyColorRgb = undefined;
    var background: vt.GhosttyColorRgb = undefined;
    var palette: [256]vt.GhosttyColorRgb = undefined;
    if (vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_FOREGROUND, &foreground) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_BACKGROUND, &background) != vt.GHOSTTY_SUCCESS or
        vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_COLOR_PALETTE, &palette) != vt.GHOSTTY_SUCCESS) return null;
    var out: Colors = .{ .foreground = rgbHex(foreground), .background = rgbHex(background), .palette = undefined };
    for (palette, &out.palette) |rgb, *slot| slot.* = rgbHex(rgb);
    return out;
}

/// A color as 0xRRGGBB.
pub fn rgbHex(rgb: vt.GhosttyColorRgb) u32 {
    return @as(u32, rgb.r) << 16 | @as(u32, rgb.g) << 8 | rgb.b;
}

fn set(config: *Config, key: []const u8, value: []const u8) error{ UnknownKey, InvalidValue }!void {
    if (std.mem.eql(u8, key, "font-family")) {
        if (value.len == 0) {
            config.font_family = fixed("Menlo");
            config.font_family_named = false;
            return;
        }
        const start = if (config.font_family_named) std.mem.indexOfScalar(u8, &config.font_family, 0).? + 1 else 0;
        if (start + value.len >= config.font_family.len) return error.InvalidValue;
        if (start == 0) @memset(&config.font_family, 0) else config.font_family[start - 1] = '\n';
        @memcpy(config.font_family[start..][0..value.len], value);
        config.font_family_named = true;
    } else if (std.mem.eql(u8, key, "font-size")) {
        const size = std.fmt.parseFloat(f64, value) catch return error.InvalidValue;
        if (!(size >= font_sizes.min and size <= font_sizes.max)) return error.InvalidValue;
        config.font_size = size;
    } else if (std.mem.eql(u8, key, "background-opacity")) {
        config.background_opacity = try fraction(value);
    } else if (std.mem.eql(u8, key, "background-gradient")) {
        config.background_gradient = try fraction(value);
    } else if (std.mem.eql(u8, key, "window-width")) {
        config.window_width = try whole(value, window_widths);
    } else if (std.mem.eql(u8, key, "window-height")) {
        config.window_height = try whole(value, window_heights);
    } else if (std.mem.eql(u8, key, "mascot")) {
        config.mascot = try boolean(value);
    } else if (std.mem.eql(u8, key, "mascot-chime")) {
        config.mascot_chime = try boolean(value);
    } else if (std.mem.eql(u8, key, "notifications")) {
        config.notifications = try boolean(value);
    } else if (std.mem.eql(u8, key, "macos-auto-secure-input")) {
        config.auto_secure_input = try boolean(value);
    } else if (std.mem.eql(u8, key, "remote-control")) {
        config.remote_control = try boolean(value);
    } else if (std.mem.eql(u8, key, "claude-plugin")) {
        config.claude_plugin = try boolean(value);
    } else if (std.mem.eql(u8, key, "changes-panel")) {
        config.changes_panel = try boolean(value);
    } else if (std.mem.eql(u8, key, "links-panel")) {
        config.links_panel = try boolean(value);
    } else if (std.mem.eql(u8, key, "usage-panel")) {
        config.usage_panel = try boolean(value);
    } else if (std.mem.eql(u8, key, "claude")) {
        config.claude = try boolean(value);
    } else if (std.mem.eql(u8, key, "claude-keep-awake")) {
        config.claude_keep_awake = try boolean(value);
    } else if (std.mem.eql(u8, key, "auto-update")) {
        if (std.mem.eql(u8, value, "check")) config.auto_update = true else if (std.mem.eql(u8, value, "off")) config.auto_update = false else return error.InvalidValue;
    } else if (std.mem.eql(u8, key, "closed-tab-retention")) {
        if (std.mem.eql(u8, value, "none")) {
            config.closed_tab_days = 0;
            return;
        }
        if (!std.mem.endsWith(u8, value, "d")) return error.InvalidValue;
        config.closed_tab_days = try whole(value[0 .. value.len - 1], retention_days);
    } else if (std.mem.eql(u8, key, "editor")) {
        if (value.len >= config.editor.len) return error.InvalidValue;
        config.editor = @splat(0);
        @memcpy(config.editor[0..value.len], value);
    } else if (std.mem.eql(u8, key, "link-trusted-domain")) {
        const list = &config.link_trusted_domains;
        if (value.len == 0) {
            list.* = @splat(0);
            return;
        }
        for (value) |c| if (c <= ' ' or c == '/' or c == std.ascii.control_code.del) return error.InvalidValue;
        const end = std.mem.indexOfScalar(u8, list, 0).?;
        const start = if (end == 0) 0 else end + 1;
        if (start + value.len >= list.len) return error.InvalidValue;
        if (start > 0) list[end] = '\n';
        for (value, list[start..][0..value.len]) |c, *slot| slot.* = std.ascii.toLower(c);
    } else if (std.mem.eql(u8, key, "language")) {
        config.language = std.meta.stringToEnum(Language, value) orelse return error.InvalidValue;
    } else if (std.mem.eql(u8, key, "appearance")) {
        config.appearance = std.meta.stringToEnum(Appearance, value) orelse return error.InvalidValue;
    } else if (std.mem.eql(u8, key, "macos-option-as-alt")) {
        config.option_as_alt = std.meta.stringToEnum(OptionAsAlt, value) orelse return error.InvalidValue;
    } else if (std.mem.eql(u8, key, "foreground")) {
        config.foreground = try color(value);
    } else if (std.mem.eql(u8, key, "background")) {
        config.background = try color(value);
    } else if (std.mem.eql(u8, key, "keybind")) {
        try config.keybind(value);
    } else if (std.mem.eql(u8, key, "palette")) {
        var index: u8 = 0;
        var rgb: vt.GhosttyColorRgb = undefined;
        if (vt.ghostty_color_parse_palette_entry(value.ptr, value.len, &index, &rgb) != vt.GHOSTTY_SUCCESS) return error.InvalidValue;
        config.palette[index] = rgb;
    } else return error.UnknownKey;
}

/// A keybind line's value, as in Ghostty: clear, which takes every key off, or a key, = and an action, or unbind to
/// take the key off. An action's name has no =, so the last = ends the key (cmd+==reset_font_size).
fn keybind(config: *Config, value: []const u8) error{InvalidValue}!void {
    if (std.mem.eql(u8, value, "clear")) {
        config.keybind_count = 0;
        return;
    }
    const eq = std.mem.lastIndexOfScalar(u8, value, '=') orelse return error.InvalidValue;
    const bind = try trigger(value[0..eq]);
    const name = value[eq + 1 ..];
    const action: ?Action = if (std.mem.eql(u8, name, "unbind")) null else std.meta.stringToEnum(Action, name) orelse
        return error.InvalidValue;
    var kept: u16 = 0;
    for (config.keybinds[0..config.keybind_count]) |old| {
        if (old.key == bind.key and old.mods == bind.mods) continue;
        config.keybinds[kept] = old;
        kept += 1;
    }
    config.keybind_count = kept;
    const bound = action orelse return;
    if (kept == config.keybinds.len) return error.InvalidValue;
    config.keybinds[kept] = .{ .action = @tagName(bound).ptr, .key = bind.key, .mods = bind.mods };
    config.keybind_count += 1;
}

const Trigger = struct { key: u32, mods: u8 };

/// A key and its modifiers as Ghostty writes them: the modifiers' names, then the key, joined with +, as cmd+shift+d.
fn trigger(text: []const u8) error{InvalidValue}!Trigger {
    var mods: u8 = 0;
    const plus = std.mem.lastIndexOfScalar(u8, text, '+');
    if (plus) |at| {
        var names = std.mem.splitScalar(u8, text[0..at], '+');
        next: while (names.next()) |part| {
            for (modifier_names) |modifier| {
                if (!std.mem.eql(u8, part, modifier.name)) continue;
                mods |= modifier.mods;
                continue :next;
            }
            return error.InvalidValue;
        }
    }
    const name = if (plus) |at| text[at + 1 ..] else text;
    if (name.len == 0) return error.InvalidValue;
    for (key_names) |key| if (std.mem.eql(u8, name, key.name)) return .{ .key = key.code, .mods = mods };
    if (name.len > 1 and name[0] == 'f') {
        const number = std.fmt.parseInt(u8, name[1..], 10) catch return error.InvalidValue;
        if (number < 1 or number > function_keys) return error.InvalidValue;
        return .{ .key = f1_function_key + number - 1, .mods = mods };
    }
    // Else one character. A capital letter is the letter with Shift, as a menu takes it.
    const len = std.unicode.utf8ByteSequenceLength(name[0]) catch return error.InvalidValue;
    if (len != name.len) return error.InvalidValue;
    const code = std.unicode.utf8Decode(name) catch return error.InvalidValue;
    if (code <= ' ' or code == std.ascii.control_code.del) return error.InvalidValue;
    if (code < 0x80 and std.ascii.isUpper(@intCast(code)))
        return .{ .key = std.ascii.toLower(@intCast(code)), .mods = mods | Mods.shift };
    return .{ .key = code, .mods = mods };
}

/// The modifiers' names in a keybind line, Ghostty's.
const modifier_names = [_]struct { name: []const u8, mods: u8 }{
    .{ .name = "shift", .mods = Mods.shift },
    .{ .name = "ctrl", .mods = Mods.ctrl },
    .{ .name = "control", .mods = Mods.ctrl },
    .{ .name = "alt", .mods = Mods.alt },
    .{ .name = "opt", .mods = Mods.alt },
    .{ .name = "option", .mods = Mods.alt },
    .{ .name = "cmd", .mods = Mods.super },
    .{ .name = "command", .mods = Mods.super },
    .{ .name = "super", .mods = Mods.super },
};

/// The keys a keybind line names, by Ghostty's names, with the character or AppKit's code (NSUpArrowFunctionKey and the
/// like) a menu item takes for them. Config.swift's keySymbols shows the codes.
const key_names = [_]struct { name: []const u8, code: u32 }{
    .{ .name = "enter", .code = '\r' },
    .{ .name = "return", .code = '\r' },
    .{ .name = "tab", .code = '\t' },
    .{ .name = "backspace", .code = std.ascii.control_code.bs },
    .{ .name = "escape", .code = std.ascii.control_code.esc },
    .{ .name = "space", .code = ' ' },
    .{ .name = "plus", .code = '+' },
    .{ .name = "equal", .code = '=' },
    .{ .name = "minus", .code = '-' },
    .{ .name = "comma", .code = ',' },
    .{ .name = "period", .code = '.' },
    .{ .name = "bracket_left", .code = '[' },
    .{ .name = "bracket_right", .code = ']' },
    .{ .name = "arrow_up", .code = 0xF700 },
    .{ .name = "up", .code = 0xF700 },
    .{ .name = "arrow_down", .code = 0xF701 },
    .{ .name = "down", .code = 0xF701 },
    .{ .name = "arrow_left", .code = 0xF702 },
    .{ .name = "left", .code = 0xF702 },
    .{ .name = "arrow_right", .code = 0xF703 },
    .{ .name = "right", .code = 0xF703 },
    .{ .name = "delete", .code = 0xF728 },
    .{ .name = "home", .code = 0xF729 },
    .{ .name = "end", .code = 0xF72B },
    .{ .name = "page_up", .code = 0xF72C },
    .{ .name = "page_down", .code = 0xF72D },
};
/// F1 to F12 (f1 in a keybind line), from AppKit's code for F1 (NSF1FunctionKey) on.
const function_keys = 12;
const f1_function_key: u32 = 0xF704;

/// The keys bound before the file's keybind lines, in the menus' order, as the first key for an action is the one its
/// menu item shows. Most are Ghostty's keys on macOS.
const default_keybinds = [_][]const u8{
    "cmd+,=open_config",
    "cmd+h=hide",
    "cmd+alt+h=hide_others",
    "cmd+q=quit",
    "cmd+n=new_window",
    "cmd+t=new_tab",
    "cmd+shift+t=reopen_closed_tab",
    "cmd+d=new_split:right",
    "cmd+shift+d=new_split:down",
    "cmd+w=close_surface",
    "cmd+alt+w=close_tab",
    "cmd+shift+w=close_window",
    "cmd+c=copy_to_clipboard",
    "cmd+v=paste_from_clipboard",
    "cmd+shift+v=paste_from_selection",
    "cmd+a=select_all",
    "cmd+k=clear_screen",
    "cmd+f=start_search",
    "cmd+g=navigate_search:next",
    "cmd+shift+g=navigate_search:previous",
    "cmd+e=search_selection",
    "cmd+b=toggle_tab_bar",
    "cmd+j=toggle_changes_panel",
    "cmd+shift+j=toggle_links_panel",
    "cmd+alt+j=toggle_usage_panel",
    "cmd+up=jump_to_prompt:-1",
    "cmd+down=jump_to_prompt:1",
    "cmd+shift+up=jump_to_prompt:-1",
    "cmd+shift+down=jump_to_prompt:1",
    "cmd+page_up=scroll_page_up",
    "cmd+page_down=scroll_page_down",
    "cmd+home=scroll_to_top",
    "cmd+end=scroll_to_bottom",
    "cmd+0=reset_font_size",
    "cmd+plus=increase_font_size:1",
    // Cmd-= as well, since + needs Shift on a US keyboard.
    "cmd+equal=increase_font_size:1",
    "cmd+minus=decrease_font_size:1",
    "cmd+ctrl+f=toggle_fullscreen",
    // Cmd-Return as well, as in Ghostty.
    "cmd+enter=toggle_fullscreen",
    "cmd+m=minimize",
    "cmd+[=goto_split:previous",
    "cmd+]=goto_split:next",
    "cmd+alt+up=goto_split:up",
    "cmd+alt+down=goto_split:down",
    "cmd+alt+left=goto_split:left",
    "cmd+alt+right=goto_split:right",
    "cmd+shift+enter=toggle_split_zoom",
    "cmd+ctrl+equal=equalize_splits",
    "cmd+ctrl+up=resize_split:up,10",
    "cmd+ctrl+down=resize_split:down,10",
    "cmd+ctrl+left=resize_split:left,10",
    "cmd+ctrl+right=resize_split:right,10",
    "cmd+{=previous_tab",
    "cmd+}=next_tab",
    "cmd+1=goto_tab:1",
    "cmd+2=goto_tab:2",
    "cmd+3=goto_tab:3",
    "cmd+4=goto_tab:4",
    "cmd+5=goto_tab:5",
    "cmd+6=goto_tab:6",
    "cmd+7=goto_tab:7",
    "cmd+8=goto_tab:8",
    "cmd+9=last_tab",
};
/// The keys bound at once: the defaults and about two hundred more.
const keybind_capacity = 256;

/// The font sizes the file takes, in points. Config.swift's fontSizes is the same.
const font_sizes = .{ .min = 4, .max = 200 };
/// The cells a window-width or window-height line takes. Config.swift's windowWidths and windowHeights are the same.
const window_widths = .{ .min = 10, .max = 1000 };
const window_heights = .{ .min = 4, .max = 1000 };
/// The bytes of a text setting (font-family's fonts, editor), its closing NUL included.
const text_capacity = 513;
/// The bytes of the trusted domains, one per line, the closing NUL included: room for a few hundred.
const trusted_capacity = 8193;
/// The days a closed-tab-retention line takes.
const retention_days = .{ .min = 1, .max = 365 };

/// A whole number in range, such as a window's cells.
fn whole(value: []const u8, range: anytype) error{InvalidValue}!u16 {
    const n = std.fmt.parseInt(u16, value, 10) catch return error.InvalidValue;
    return if (n >= range.min and n <= range.max) n else error.InvalidValue;
}

/// A number from 0 to 1.
fn fraction(value: []const u8) error{InvalidValue}!f64 {
    const n = std.fmt.parseFloat(f64, value) catch return error.InvalidValue;
    return if (n >= 0 and n <= 1) n else error.InvalidValue;
}

fn boolean(value: []const u8) error{InvalidValue}!bool {
    if (std.mem.eql(u8, value, "true")) return true;
    if (std.mem.eql(u8, value, "false")) return false;
    return error.InvalidValue;
}

fn color(value: []const u8) error{InvalidValue}!vt.GhosttyColorRgb {
    var rgb: vt.GhosttyColorRgb = undefined;
    if (vt.ghostty_color_parse(value.ptr, value.len, &rgb) != vt.GHOSTTY_SUCCESS) return error.InvalidValue;
    return rgb;
}

fn unquote(value: []const u8) []const u8 {
    return if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') value[1 .. value.len - 1] else value;
}

fn fail(config: *Config, line: usize, kind: Problem.Kind, key_start: usize, key_len: usize) void {
    if (config.problem_count == config.problems.len) return;
    config.problems[config.problem_count] = .{
        .line = std.math.lossyCast(u32, line),
        .key_start = std.math.lossyCast(u32, key_start),
        .key_len = std.math.lossyCast(u32, key_len),
        .kind = kind,
    };
    config.problem_count += 1;
}

fn fixed(comptime text: []const u8) [text_capacity]u8 {
    var out: [text_capacity]u8 = @splat(0);
    @memcpy(out[0..text.len], text);
    return out;
}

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

test "the update check is on unless the file turns it off" {
    try std.testing.expect(parse("").values().auto_update);
    try std.testing.expect(!parse("auto-update = off").values().auto_update);
    const v = parse("auto-update = off\nauto-update = download").values();
    try std.testing.expect(!v.auto_update);
    try std.testing.expectEqual(@as(usize, 1), v.problem_count);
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

test "closed tabs are kept a day unless the file says how many days, or none" {
    try std.testing.expectEqual(@as(u16, 1), parse("").values().closed_tab_days);
    try std.testing.expectEqual(@as(u16, 7), parse("closed-tab-retention = 7d").values().closed_tab_days);
    try std.testing.expectEqual(@as(u16, 0), parse("closed-tab-retention = none").values().closed_tab_days);
    const bad = parse("closed-tab-retention = 7d\nclosed-tab-retention = 7\nclosed-tab-retention = 0d\nclosed-tab-retention = 366d");
    try std.testing.expectEqual(@as(u16, 7), bad.values().closed_tab_days);
    try std.testing.expectEqual(@as(usize, 3), bad.values().problem_count);
}

test "remote control is off unless the file turns it on" {
    const off = parse("");
    try std.testing.expect(!off.values().remote_control);
    const on = parse("remote-control = true");
    try std.testing.expect(on.values().remote_control);
    const bad = parse("remote-control = true\nremote-control = yes");
    try std.testing.expect(bad.values().remote_control);
    const v = bad.values();
    try std.testing.expectEqualSlices(Problem, &.{.{ .line = 2, .key_start = 22, .key_len = 14, .kind = .invalid_value }}, v.problems[0..v.problem_count]);
}

test "claude gets upaa's plugin unless the file turns it off" {
    try std.testing.expect(parse("").values().claude_plugin);
    try std.testing.expect(!parse("claude-plugin = false").values().claude_plugin);
}

test "the mascot tells the time unless the file turns it off" {
    try std.testing.expect(parse("").values().mascot_chime);
    try std.testing.expect(!parse("mascot-chime = false").values().mascot_chime);
}

test "notifications go to macOS unless the file turns them off" {
    try std.testing.expect(parse("").values().notifications);
    try std.testing.expect(!parse("notifications = false").values().notifications);
}

test "a password asked for turns Secure Keyboard Entry on unless the file turns that off" {
    try std.testing.expect(parse("").values().auto_secure_input);
    try std.testing.expect(!parse("macos-auto-secure-input = false").values().auto_secure_input);
}

test "the panels are on unless the file turns them off" {
    const on = parse("").values();
    try std.testing.expect(on.changes_panel and on.links_panel and on.usage_panel);
    const off = parse("changes-panel = false\nlinks-panel = false\nusage-panel = false").values();
    try std.testing.expect(!off.changes_panel and !off.links_panel and !off.usage_panel);
}

test "upaa works with Claude Code unless the file turns it off" {
    try std.testing.expect(parse("").values().claude);
    try std.testing.expect(!parse("claude = false").values().claude);
}

test "the Mac sleeps while Claude Code works unless the file keeps it awake" {
    try std.testing.expect(!parse("").values().claude_keep_awake);
    try std.testing.expect(parse("claude-keep-awake = true").values().claude_keep_awake);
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
        \\keybind = "ctrl+opt+f5=toggle_usage_panel"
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
    try std.testing.expectEqual(Trigger{ .key = 0xF708, .mods = Mods.ctrl | Mods.alt }, Trigger{ .key = last.key, .mods = last.mods });

    const cleared = parse("keybind = cmd+b=new_tab\nkeybind = clear\nkeybind = opt+up=goto_split:up");
    try std.testing.expectEqual(@as(usize, 1), cleared.values().keybind_count);
    try std.testing.expectEqual(Trigger{ .key = 0xF700, .mods = Mods.alt }, firstKey(&cleared, "goto_split:up").?);

    const bad = parse(
        \\keybind = cmd+b
        \\keybind = hyper+b=new_tab
        \\keybind = cmd+b=new_tabs
        \\keybind = cmd+bb=new_tab
        \\keybind = cmd+=new_tab
        \\keybind = cmd+f13=new_tab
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

// Throwaway probe for #351, run once in CI on a draft pull request. Not for merging.
test "probe kitty graphics (#351)" {
    const Reply = struct {
        var buf: [512]u8 = undefined;
        var len: usize = 0;
        fn write(_: vt.GhosttyTerminal, _: ?*anyopaque, data: [*c]const u8, n: usize) callconv(.c) void {
            const take = @min(n, buf.len - len);
            @memcpy(buf[len..][0..take], data[0..take]);
            len += take;
        }
    };
    var terminal: vt.GhosttyTerminal = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_terminal_new(null, &terminal, 80, 24));
    defer vt.ghostty_terminal_free(terminal);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_WRITE_PTY, @ptrCast(&Reply.write));

    var limit: u64 = 0;
    const limit_result = vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_KITTY_IMAGE_STORAGE_LIMIT, &limit);
    std.debug.print("PROBE storage limit: result={d} limit={d}\n", .{ limit_result, limit });

    const query = "\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\";
    vt.ghostty_terminal_vt_write(terminal, query.ptr, query.len);
    std.debug.print("PROBE query reply: {any}\n", .{Reply.buf[0..Reply.len]});
    std.debug.print("PROBE query reply text: {s}\n", .{Reply.buf[0..Reply.len]});
    Reply.len = 0;

    // A 256x256 RGBA image, transmitted only (a=t), in chunks of 4096 base64 characters.
    const side = 256;
    const pixels = try std.testing.allocator.alloc(u8, side * side * 4);
    defer std.testing.allocator.free(pixels);
    @memset(pixels, 0x7f);
    const encoder = std.base64.standard.Encoder;
    const encoded = try std.testing.allocator.alloc(u8, encoder.calcSize(pixels.len));
    defer std.testing.allocator.free(encoded);
    _ = encoder.encode(encoded, pixels);
    const chunk = 4096;
    var offset: usize = 0;
    var header_buf: [128]u8 = undefined;
    while (offset < encoded.len) : (offset += chunk) {
        const end = @min(offset + chunk, encoded.len);
        const more: u8 = if (end < encoded.len) 1 else 0;
        const header = if (offset == 0)
            try std.fmt.bufPrint(&header_buf, "\x1b_Ga=t,i=7,f=32,s={d},v={d},m={d};", .{ side, side, more })
        else
            try std.fmt.bufPrint(&header_buf, "\x1b_Gm={d};", .{more});
        vt.ghostty_terminal_vt_write(terminal, header.ptr, header.len);
        vt.ghostty_terminal_vt_write(terminal, encoded[offset..end].ptr, end - offset);
        vt.ghostty_terminal_vt_write(terminal, "\x1b\\", 2);
    }
    std.debug.print("PROBE transmit reply text: {s}\n", .{Reply.buf[0..Reply.len]});

    var usage = std.mem.zeroes(vt.GhosttyTerminalMemoryUsage);
    usage.size = @sizeOf(vt.GhosttyTerminalMemoryUsage);
    const usage_result = vt.ghostty_terminal_get(terminal, vt.GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &usage);
    std.debug.print("PROBE memory: result={d} primary_image_bytes={d} primary_resident_bytes={d}\n", .{ usage_result, usage.primary_image_bytes, usage.primary_resident_bytes });
}
