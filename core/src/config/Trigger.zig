//! A key with its modifiers, as a keybind line names it.
const Trigger = @This();

const std = @import("std");
const Mods = @import("../term/KeyEvent.zig").KeyEvent.Mods;

key: u32,
mods: u8,

/// A key and its modifiers as Ghostty writes them: the modifiers' names, then the key, joined with +, as cmd+shift+d.
pub fn parse(text: []const u8) error{InvalidValue}!Trigger {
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
/// F1 to F20 (f1 in a keybind line), all that macOS has a key code for, from AppKit's code for F1 (NSF1FunctionKey) on.
const function_keys = 20;
const f1_function_key: u32 = 0xF704;
