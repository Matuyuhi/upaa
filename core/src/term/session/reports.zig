//! What the program in a Session tells of itself (its title, a bell, a notification, its progress and status), and the
//! answers it gets when it asks about the terminal. libghostty-vt calls these with the mutex held.
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const Status = @import("../Status.zig").Status;
const Need = @import("../Need.zig").Need;
const version = @import("../../version.zig");

pub fn onTitleChanged(_: vt.GhosttyTerminal, userdata: ?*anyopaque) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (self.callbacks.on_title) |f| f(self.callbacks.userdata);
}

pub fn onBell(_: vt.GhosttyTerminal, userdata: ?*anyopaque) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (self.callbacks.on_bell) |f| f(self.callbacks.userdata);
}

/// A program asks for a notification (OSC 9, as Claude Code sends when it needs the user, or OSC 777 with a title, #314).
pub fn onNotification(_: vt.GhosttyTerminal, userdata: ?*anyopaque, notification: [*c]const vt.GhosttyTerminalDesktopNotification) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    const notify = self.callbacks.on_notify orelse return;
    const sent = notification.*;
    notify(self.callbacks.userdata, sent.title.ptr, sent.title.len, sent.body.ptr, sent.body.len);
}

/// A program reports how far along it is (OSC 9;4, #314). The library keeps a report until the program removes it or
/// the terminal is reset, also past the program's end; the app takes it off at the shell's prompt.
pub fn onProgress(_: vt.GhosttyTerminal, userdata: ?*anyopaque, report: [*c]const vt.GhosttyTerminalProgressReport) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    const progress = self.callbacks.on_progress orelse return;
    progress(self.callbacks.userdata, switch (report.*.state) {
        vt.GHOSTTY_TERMINAL_PROGRESS_STATE_SET => .percent,
        vt.GHOSTTY_TERMINAL_PROGRESS_STATE_ERROR => .failed,
        vt.GHOSTTY_TERMINAL_PROGRESS_STATE_INDETERMINATE => .busy,
        vt.GHOSTTY_TERMINAL_PROGRESS_STATE_PAUSE => .paused,
        else => .none,
    }, report.*.progress);
}

/// A program says what it is doing (OSC 7501, #350); setting this also answers a program that asks whether the
/// terminal takes the reports, as Claude Code does. Only the program's own report (the root record, with no id) is
/// passed on: one about a part of its work (an id) is left out. Called from inside libghostty-vt, so the mutex is
/// already held.
pub fn onProgramStatus(_: vt.GhosttyTerminal, userdata: ?*anyopaque, report: [*c]const vt.GhosttyTerminalProgramStatus) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (report.*.id.len != 0) return;
    const status: Status = switch (report.*.state) {
        vt.GHOSTTY_PROGRAM_STATUS_STATE_IDLE => .idle,
        vt.GHOSTTY_PROGRAM_STATUS_STATE_WORKING => .working,
        vt.GHOSTTY_PROGRAM_STATUS_STATE_DONE => .done,
        vt.GHOSTTY_PROGRAM_STATUS_STATE_BLOCKED => .blocked,
        vt.GHOSTTY_PROGRAM_STATUS_STATE_ERROR => .failed,
        else => .clear,
    };
    const need: Need = switch (report.*.kind) {
        vt.GHOSTTY_PROGRAM_STATUS_KIND_PERMISSION => .permission,
        vt.GHOSTTY_PROGRAM_STATUS_KIND_QUESTION => .answer,
        vt.GHOSTTY_PROGRAM_STATUS_KIND_AUTH => .login,
        else => .unsaid,
    };
    self.reported = status != .clear;
    const tell = self.callbacks.on_status orelse return;
    tell(self.callbacks.userdata, status, need, report.*.app.ptr, report.*.app.len, report.*.message.ptr, report.*.message.len);
}

/// The shell starts its prompt (OSC 133, from upaa's zsh and fish startup files): the program that reported what it
/// was doing has ended, so its report goes, as the protocol asks. A shell without them leaves that to the app, which
/// looks for the shell back in the foreground. Called from inside libghostty-vt, so the mutex is already held.
pub fn onSemanticPrompt(_: vt.GhosttyTerminal, userdata: ?*anyopaque, event: [*c]const vt.GhosttyTerminalSemanticPrompt) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (event.*.kind != vt.GHOSTTY_SEMANTIC_PROMPT_PROMPT_START or event.*.prompt_kind != vt.GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY or !self.reported) return;
    self.reported = false;
    if (self.callbacks.on_status) |tell| tell(self.callbacks.userdata, .clear, .unsaid, null, 0, null, 0);
}

/// Answers what kind of terminal this is (CSI c and its variants) as the library does by default, a VT220 with color,
/// and adds clipboard access as Ghostty does, so that a program that asks first (Vim's osc52 package, Neovim from 0.12)
/// knows its copies arrive (onClipboardWrite). Neovim 0.10 and 0.11 ask for the Ms capability instead (XTGETTCAP),
/// which libghostty-vt answers by itself (#306).
pub fn onDeviceAttributes(_: vt.GhosttyTerminal, _: ?*anyopaque, out: [*c]vt.GhosttyDeviceAttributes) callconv(.c) bool {
    const features = [_]u16{ vt.GHOSTTY_DA_FEATURE_ANSI_COLOR, vt.GHOSTTY_DA_FEATURE_CLIPBOARD };
    out.*.primary.conformance_level = vt.GHOSTTY_DA_CONFORMANCE_VT220;
    @memcpy(out.*.primary.features[0..features.len], &features);
    out.*.primary.num_features = features.len;
    out.*.secondary.device_type = vt.GHOSTTY_DA_DEVICE_TYPE_VT220;
    return true;
}

/// The name and version a program learns when it asks which terminal this is (XTVERSION, CSI > q).
pub const xtversion: []const u8 = "upaa " ++ version.current;

/// Answers XTVERSION as upaa, in place of the library's "libghostty", so that a program can tell upaa apart (#317).
pub fn onXtversion(_: vt.GhosttyTerminal, _: ?*anyopaque) callconv(.c) vt.GhosttyString {
    return .{ .ptr = xtversion.ptr, .len = xtversion.len };
}

/// Answers a program that asks whether the colors are light or dark (CSI ? 996 n) with the mode setColors last gave,
/// and not at all before it. Called from inside ghostty_terminal_vt_write, so the mutex is already held.
pub fn onColorScheme(_: vt.GhosttyTerminal, userdata: ?*anyopaque, out: [*c]vt.GhosttyColorScheme) callconv(.c) bool {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return false));
    const scheme: vt.GhosttyColorScheme = if (self.dark orelse return false) vt.GHOSTTY_COLOR_SCHEME_DARK else vt.GHOSTTY_COLOR_SCHEME_LIGHT;
    out.* = scheme;
    return true;
}

/// Answers a program that asks how big the terminal is (XTWINOPS, CSI 14, 16, 18 and 19 t), and gives the in-band
/// size reports of a program that asked for them (mode 2048), from the size resize last gave; image viewers ask for
/// the cell's size in pixels (#375). Called from inside ghostty_terminal_vt_write or ghostty_terminal_resize, so the
/// mutex is already held.
pub fn onSize(_: vt.GhosttyTerminal, userdata: ?*anyopaque, out: [*c]vt.GhosttySizeReportSize) callconv(.c) bool {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return false));
    const cols = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS);
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    if (cols == 0 or rows == 0) return false;
    out.* = .{
        .rows = rows,
        .columns = cols,
        .cell_width = self.get(u32, vt.GHOSTTY_TERMINAL_DATA_WIDTH_PX) / cols,
        .cell_height = self.get(u32, vt.GHOSTTY_TERMINAL_DATA_HEIGHT_PX) / rows,
    };
    return true;
}
