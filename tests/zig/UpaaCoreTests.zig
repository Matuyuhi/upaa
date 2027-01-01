//! upaa_core.h, which Swift reads, against the core it describes. Nothing fails to build when they differ: Swift reads
//! the wrong memory, or takes one value for another.
const std = @import("std");
const core = @import("core");
const header = @import("upaa_core");
const c = @import("posix");
const testing = std.testing;
const wait = @import("waitForText.zig");

/// Each struct of the header, and the core's.
const structs = .{
    .{ header.UpaaConfigProblem, core.Config.Problem },
    .{ header.UpaaKeybind, core.Config.Keybind },
    .{ header.UpaaConfigValues, core.Config.Values },
    .{ header.UpaaConfigColors, core.Config.Colors },
    .{ header.UpaaLinkCheck, core.Check.Result },
    .{ header.UpaaSessionCallbacks, core.Session.Callbacks },
    .{ header.UpaaKeyEvent, core.Session.KeyEvent },
    .{ header.UpaaPointer, core.Session.Pointer },
    .{ header.UpaaOutput, core.Session.Output },
    .{ header.UpaaMetrics, core.Face.Metrics },
    .{ header.UpaaFrame, core.Frame.Info },
    .{ header.UpaaAtlasRows, core.Atlas.Rows },
    .{ header.UpaaPreedit, core.Preedit },
    .{ header.UpaaScreenText, core.ScreenText },
};

/// Each group of the header's values: what their names begin with, and the core's enum, or struct of constants, with
/// the rest of the name in lowercase.
const values = .{
    .{ "UPAA_CONFIG_", core.Config.Problem.Kind },
    .{ "UPAA_LANGUAGE_", core.Config.Language },
    .{ "UPAA_APPEARANCE_", core.Config.Appearance },
    .{ "UPAA_OPTION_AS_ALT_", core.Config.OptionAsAlt },
    .{ "UPAA_LINK_", core.Check.Verdict },
    .{ "UPAA_LINK_REASON_", core.Check.Reason },
    .{ "UPAA_LINK_", core.Check },
    .{ "UPAA_PROGRESS_", core.Session.Progress },
    .{ "UPAA_STATUS_", core.Session.Status },
    .{ "UPAA_NEED_", core.Session.Need },
    .{ "UPAA_START_", core.Session.StartFailure },
    .{ "UPAA_KEY_", core.Session.KeyEvent.Action },
    .{ "UPAA_MOD_", core.Session.KeyEvent.Mods },
    .{ "UPAA_POINTER_", core.Session.Pointer.Kind },
    .{ "UPAA_PASTE_", core.Session.PasteResult },
    .{ "UPAA_SCROLL_", core.ScrollBy },
    .{ "UPAA_CELL_", core.Cell.Flags },
};

test "the header's structs have the core's fields, in the same places" {
    inline for (structs) |pair| {
        const C, const Zig = pair;
        errdefer std.debug.print("in {s}\n", .{@typeName(Zig)});
        const names = @typeInfo(C).@"struct".field_names;
        const zig_names = @typeInfo(Zig).@"struct".field_names;
        if (names.len != zig_names.len) return error.DifferentFieldCount;
        inline for (names, zig_names) |name, zig_name| {
            try testing.expectEqualStrings(name, zig_name);
            try expectSamePlace(C, name, @offsetOf(Zig, zig_name), @FieldType(Zig, zig_name));
        }
        try testing.expectEqual(@sizeOf(C), @sizeOf(Zig));
    }
}

test "each struct in the header is compared" {
    @setEvalBranchQuota(1_000_000);
    inline for (@typeInfo(header).@"struct".decl_names) |name| {
        if (comptime !std.mem.startsWith(u8, name, "Upaa")) continue;
        const Struct = @field(header, name);
        // UpaaSession and the like are opaque: Swift only passes their pointers.
        if (@typeInfo(Struct) != .@"struct") continue;
        errdefer std.debug.print("{s}\n", .{name});
        // The cell has a test of its own, since the core's holds the glyph in a struct.
        try testing.expect(Struct == header.UpaaCell or comptime isCompared(Struct));
    }
}

test "the header's cell has the core's fields, the glyph's one by one, in the same places" {
    const C = header.UpaaCell;
    const Cell = core.Cell;
    const Glyph = @FieldType(Cell, "glyph");
    inline for (@typeInfo(C).@"struct".field_names) |name| {
        if (comptime std.mem.startsWith(u8, name, "glyph_")) {
            const part = name["glyph_".len..];
            try expectSamePlace(C, name, @offsetOf(Cell, "glyph") + @offsetOf(Glyph, part), @FieldType(Glyph, part));
        } else try expectSamePlace(C, name, @offsetOf(Cell, name), @FieldType(Cell, name));
    }
    try testing.expectEqual(@sizeOf(C), @sizeOf(Cell));
}

test "each value in the header is the core's" {
    @setEvalBranchQuota(1_000_000);
    inline for (@typeInfo(header).@"struct".decl_names) |name| {
        // UPAA_CORE_H keeps the header from being read twice.
        if (comptime !std.mem.startsWith(u8, name, "UPAA_") or std.mem.eql(u8, name, "UPAA_CORE_H")) continue;
        errdefer std.debug.print("{s}\n", .{name});
        const value = (comptime coreValue(name)) orelse return error.NotInCore;
        try testing.expectEqual(value, @field(header, name));
    }
}

test "each value of the core's enums is in the header" {
    @setEvalBranchQuota(1_000_000);
    inline for (values) |group| {
        const prefix, const Values = group;
        if (@typeInfo(Values) != .@"enum") continue;
        inline for (comptime std.enums.values(Values)) |value| {
            const name = comptime prefix ++ upper(@tagName(value));
            errdefer std.debug.print("{s}\n", .{name});
            try testing.expect(@hasDecl(header, name));
        }
    }
}

test "the config's values reach the header's struct, from the first to the last" {
    const text = "font-family = Monaco\nwindow-width = 120\nclaude-output-button = false\nnot a setting\n";
    const config = header.upaa_config_new(text, text.len) orelse return error.OutOfMemory;
    defer header.upaa_config_free(config);
    const read = header.upaa_config_values(config);
    try testing.expectEqualStrings("Monaco", std.mem.span(read.font_family));
    try testing.expectEqual(120, read.window_width);
    try testing.expect(!read.claude_output_button);
    try testing.expectEqual(1, read.problem_count);
    try testing.expectEqual(4, read.problems[0].line);
    try testing.expectEqual(header.UPAA_CONFIG_NOT_KEY_VALUE, read.problems[0].kind);
}

test "no text is a config with nothing set, and a link that is refused" {
    const config = header.upaa_config_new(null, 0) orelse return error.OutOfMemory;
    defer header.upaa_config_free(config);
    try testing.expectEqual(0, header.upaa_config_values(config).problem_count);

    var check: header.UpaaLinkCheck = undefined;
    header.upaa_link_check(config, "", 0, &check);
    try testing.expectEqual(header.UPAA_LINK_REFUSE, check.verdict);
    try testing.expectEqual(header.UPAA_LINK_REASON_MALFORMED, check.reason);
}

test "text longer than the room for it is cut, and its whole length returned" {
    const screen = "hello";
    const session = header.upaa_session_new(20, 3, "read _", null, null, screen, screen.len, null, null) orelse
        return error.NoSession;
    defer header.upaa_session_free(session);
    var out: [screen.len]u8 = @splat('-');
    try testing.expectEqual(5, header.upaa_session_plain_text(session, &out, 2));
    try testing.expectEqualStrings("he---", &out);
    try testing.expectEqual(5, header.upaa_session_plain_text(session, &out, 0));
}

test "the shell's agent comes whole or not at all, and a line goes only under a command that runs" {
    const agent = "/tmp/agent";
    // Reports what upaa's startup files do, once a line is typed.
    const shell = "read _; printf '\\033]7385;agent=%s;" ++ agent ++ "\\007\\033]7385;run=%s;ssh\\007' \"$UPAA_REPORT_KEY\" \"$UPAA_REPORT_KEY\"; read _";
    const session = header.upaa_session_new(20, 3, shell, null, null, null, 0, null, null) orelse return error.NoSession;
    defer header.upaa_session_free(session);
    var out: [agent.len]u8 = undefined;
    try testing.expectEqual(0, header.upaa_session_ssh_agent(session, &out, out.len));
    for ([_][]const u8{ "old", "" }) |line| try testing.expect(!header.upaa_session_warn(session, line.ptr, line.len));

    header.upaa_session_write(session, "\n", 1);
    for (0..wait.limit_us / wait.step_us) |_| {
        if (header.upaa_session_warn(session, "old", 3)) break;
        _ = c.usleep(wait.step_us);
    } else return error.Timeout;
    try testing.expectEqual(agent.len, header.upaa_session_ssh_agent(session, &out, out.len));
    try testing.expectEqualStrings(agent, &out);
    try testing.expectEqual(0, header.upaa_session_ssh_agent(session, &out, out.len - 1));
    try testing.expectEqual(0, header.upaa_session_ssh_agent(session, &out, 0));
}

fn expectSamePlace(comptime C: type, comptime name: []const u8, offset: usize, comptime Field: type) !void {
    errdefer std.debug.print("{s}\n", .{name});
    try testing.expectEqual(offset, @offsetOf(C, name));
    try testing.expectEqual(@sizeOf(Field), @sizeOf(@FieldType(C, name)));
}

fn isCompared(comptime Struct: type) bool {
    inline for (structs) |pair| {
        if (pair[0] == Struct) return true;
    }
    return false;
}

/// The core's value for a name of the header's, or null when no group has it.
fn coreValue(comptime name: []const u8) ?comptime_int {
    inline for (values) |group| {
        const prefix, const Values = group;
        if (!std.mem.startsWith(u8, name, prefix)) continue;
        const rest = lower(name[prefix.len..]);
        if (@typeInfo(Values) == .@"enum") {
            if (@hasField(Values, rest)) return @intFromEnum(@field(Values, rest));
        } else if (@hasDecl(Values, rest)) return @field(Values, rest);
    }
    return null;
}

fn upper(comptime text: []const u8) []const u8 {
    var out: [text.len]u8 = undefined;
    const final = std.ascii.upperString(&out, text)[0..text.len].*;
    return &final;
}

fn lower(comptime text: []const u8) []const u8 {
    var out: [text.len]u8 = undefined;
    const final = std.ascii.lowerString(&out, text)[0..text.len].*;
    return &final;
}
