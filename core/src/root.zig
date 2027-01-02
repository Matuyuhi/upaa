//! Functions exported to C (corresponds to Sources/CUpaaCore/include/upaa_core.h).
//! Only export fn lives here; the implementation is in each module.
const std = @import("std");
const vt = @import("ghostty");
const Renderer = @import("render/Renderer.zig");
// pub is what the tests in tests/zig see.
pub const Mascot = @import("render/Mascot.zig");
pub const Atlas = @import("font/Atlas.zig");
pub const version = @import("version.zig");
pub const Session = @import("term/Session.zig");
pub const Config = @import("Config.zig");
pub const Cell = @import("render/Cell.zig").Cell;
pub const Frame = @import("render/Frame.zig");
pub const SeenCells = @import("render/SeenCells.zig");
pub const Preedit = @import("render/Preedit.zig").Preedit;
pub const ScreenText = @import("render/ScreenText.zig").ScreenText;
pub const Face = @import("font/Face.zig");
pub const Check = @import("link/Check.zig");
pub const Outbox = @import("term/Outbox.zig");
pub const Cluster = @import("term/Cluster.zig");
pub const TypedEcho = @import("term/TypedEcho.zig");
pub const Pty = @import("term/Pty.zig");
pub const file_limit = @import("term/file_limit.zig");
pub const ShellCommand = @import("term/ShellCommand.zig");
pub const keymap = @import("term/keymap.zig");
pub const typed_name = @import("term/typed_name.zig");

/// Zig gives each thread it starts 256 KB for the handler of a crash, which only a program of its own installs. Every pane
/// has such a thread (Session.readLoop).
pub const std_options: std.Options = .{ .signal_stack_size = null };

/// upaa's own version (.version in build.zig.zon).
export fn upaa_version() [*:0]const u8 {
    return version.current.ptr;
}

/// True if candidate (in the form "v0.2.0") is newer than the current version.
export fn upaa_version_is_newer(candidate: [*:0]const u8) bool {
    return version.isNewer(std.mem.span(candidate));
}

// Config file

/// Reads the text of the config file (UTF-8). Settings it does not name keep their defaults. null only when out of memory.
export fn upaa_config_new(text: ?[*]const u8, len: usize) ?*Config {
    const config = std.heap.c_allocator.create(Config) catch return null;
    config.* = Config.parse(if (text) |t| t[0..len] else "");
    return config;
}

export fn upaa_config_free(config: *Config) void {
    std.heap.c_allocator.destroy(config);
}

/// The terminal's default background in light or dark mode, as 0xRRGGBB.
export fn upaa_config_background(config: *const Config, dark: bool) u32 {
    return Config.rgbHex(config.defaultBackground(dark));
}

/// The colors a terminal gets in light or dark mode, as 0xRRGGBB, into out. false when they cannot be read.
export fn upaa_config_colors(config: *const Config, dark: bool, out: *Config.Colors) bool {
    out.* = config.colors(dark) orelse return false;
    return true;
}

export fn upaa_config_values(config: *const Config) Config.Values {
    return config.values();
}

/// Checks a link before it opens (#254), against config's trusted domains, into out.
export fn upaa_link_check(config: *const Config, url: [*]const u8, len: usize, out: *Check.Result) void {
    Check.run(url[0..len], config.trustedDomains(), out);
}

// Terminal session

/// If command is null, starts the login shell; otherwise starts /bin/sh -c command. cwd null starts in the default directory.
/// integration_dir is the directory with upaa's startup files for the login shell, as for Pty.spawn. screen is output to
/// show before the shell's (VT sequences, such as upaa_session_history's), screen_len bytes of it.
/// The colors are libghostty-vt's until upaa_session_set_colors.
export fn upaa_session_new(cols: u16, rows: u16, command: ?[*:0]const u8, cwd: ?[*:0]const u8, integration_dir: ?[*:0]const u8, screen: ?[*]const u8, screen_len: usize, callbacks: ?*const Session.Callbacks, failure: ?*Session.StartFailure) ?*Session {
    return Session.create(.{
        .size = .{ .cols = cols, .rows = rows },
        .command = command,
        .cwd = cwd,
        .integration_dir = integration_dir,
        .screen = if (screen) |s| s[0..screen_len] else "",
        .callbacks = if (callbacks) |cb| cb.* else .{},
    }) catch |err| {
        if (failure) |out| out.* = .of(err);
        return null;
    };
}

/// Sets the default colors for light or dark mode: config's, and design A3's where it names none (config null: all A3's).
export fn upaa_session_set_colors(session: *Session, config: ?*const Config, dark: bool) void {
    session.setColors(config orelse &Config{}, dark);
}

export fn upaa_session_free(session: *Session) void {
    session.destroy();
}

export fn upaa_session_write(session: *Session, data: [*]const u8, len: usize) void {
    session.write(data[0..len]);
}

/// What upaa_session_scroll's amount counts. Same values as UPAA_SCROLL_* in Sources/CUpaaCore.
pub const ScrollBy = enum(u8) { rows = 0, prompts = 1, top = 2, bottom = 3, row = 4, wheel = 5, _ };

/// Moves the view through the scrollback by rows or prompts (up is negative), to its top or bottom, or to a row of it.
/// Rows of the wheel go to a full-screen program that does not ask for the mouse as up and down keys instead
/// (Session.wheel).
export fn upaa_session_scroll(session: *Session, by: u8, amount: isize) void {
    session.scroll(switch (@as(ScrollBy, @enumFromInt(by))) {
        .wheel => return session.wheel(amount),
        .rows => .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA, .value = .{ .delta = amount } },
        .prompts => .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT, .value = .{ .delta_prompt = amount } },
        .top => .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } },
        .bottom => .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM, .value = .{ .delta = 0 } },
        .row => .{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW, .value = .{ .row = @intCast(@max(amount, 0)) } },
        _ => return,
    });
}

export fn upaa_session_clear(session: *Session, erase: bool) bool {
    return session.clear(erase);
}

/// Feeds a mouse event to text selection. Returns the autoscroll direction (0 none, 1 up, 2 down).
export fn upaa_session_select(session: *Session, pointer: *const Session.Pointer) u8 {
    return session.select(pointer.*);
}

export fn upaa_session_select_cells(session: *Session, first_col: u16, first_row: u32, last_col: u16, last_row: u32) void {
    session.selectCells(.{ .x = first_col, .y = first_row }, .{ .x = last_col, .y = last_row });
}

export fn upaa_session_select_all(session: *Session) void {
    session.selectAll();
}

export fn upaa_session_select_none(session: *Session) void {
    session.selectNone();
}

/// Starts the find bar's search for needle (UTF-8) and selects the newest match. An empty needle ends the search.
export fn upaa_session_find(session: *Session, needle: [*]const u8, len: usize) void {
    session.find(needle[0..len]);
}

/// Selects the next older match (the next newer one with back), scrolling to it.
export fn upaa_session_find_next(session: *Session, back: bool) void {
    session.findNext(back);
}

/// How many matches the search has found so far. selected gets the selected one's place from the newest (1), 0 if none.
export fn upaa_session_find_count(session: *Session, selected: *usize) usize {
    return session.findCount(selected);
}

/// Whether the program asked for mouse events. If so, send clicks, movement and the wheel to upaa_session_report_mouse unless Shift is held.
export fn upaa_session_wants_mouse(session: *Session) bool {
    return session.wantsMouse();
}

/// Sends a mouse event to the program in the format it asked for.
export fn upaa_session_report_mouse(session: *Session, pointer: *const Session.Pointer) void {
    session.reportMouse(pointer.*);
}

/// Tells the program that the pane took the keyboard (gained) or gave it up, if it asked to be told (DEC mode 1004).
export fn upaa_session_report_focus(session: *Session, gained: bool) void {
    session.reportFocus(gained);
}

/// What may be a web address or the line of a file under the pointer: a hyperlink's target, or the word there. Returns the
/// full length (0 for nothing); anything beyond cap is truncated. at gets the byte the pointer is on (Session.linkAt).
export fn upaa_session_link_at(session: *Session, pointer: *const Session.Pointer, out: [*]u8, cap: usize, at: *usize) usize {
    return session.linkAt(pointer.*, out[0..cap], at);
}

/// Whether any text is selected, without writing it out.
export fn upaa_session_has_selection(session: *Session) bool {
    return session.hasSelection();
}

/// What Look Up shows for the pointer: the selected text on one row when the pointer is on it, or else the word there. Returns the
/// full length (0 for nothing); anything beyond cap is truncated. col and row get the viewport cell where it begins.
export fn upaa_session_look_up(session: *Session, pointer: *const Session.Pointer, out: [*]u8, cap: usize, col: *u16, row: *u32) usize {
    var start: vt.GhosttyPointCoordinate = undefined;
    const n = session.lookUpAt(pointer.*, out[0..cap], &start);
    col.* = start.x;
    row.* = start.y;
    return n;
}

/// Underlines address, the part found in upaa_session_link_at's text, where it is under the pointer, until the
/// next call; a null pointer takes it off. Returns whether what is underlined changed.
export fn upaa_session_underline_link(session: *Session, pointer: ?*const Session.Pointer, address: ?[*]const u8, len: usize) bool {
    return session.underlineLink(if (pointer) |p| p.* else null, if (address) |a| a[0..len] else "");
}

/// Pastes text into the shell. Returns 0 pasted, 1 rejected (could run a command; ask, then call with allow_unsafe), 2 failed.
export fn upaa_session_paste(session: *Session, text: [*]const u8, len: usize, allow_unsafe: bool) u8 {
    return @intFromEnum(session.paste(text[0..len], allow_unsafe));
}

/// Answers the clipboard read on_clipboard_read asked about: text when the user lets the program read it, null when not.
export fn upaa_session_answer_clipboard_read(session: *Session, text: ?[*]const u8, len: usize) void {
    session.answerClipboardRead(if (text) |bytes| bytes[0..len] else null);
}

/// The selected text. Returns the full length (0 if nothing is selected); anything beyond cap is truncated. -1 on failure.
export fn upaa_session_selection_text(session: *Session, out: [*]u8, cap: usize) isize {
    return @intCast(session.selectionText(out[0..cap]) orelse return -1);
}

export fn upaa_session_key(session: *Session, event: *const Session.KeyEvent) void {
    session.key(event.*);
}

export fn upaa_session_resize(session: *Session, cols: u16, rows: u16, cell_width_px: u32, cell_height_px: u32) void {
    session.resize(.{
        .cols = cols,
        .rows = rows,
        .width_px = std.math.lossyCast(u16, @as(u64, cols) * cell_width_px),
        .height_px = std.math.lossyCast(u16, @as(u64, rows) * cell_height_px),
    }, cell_width_px, cell_height_px);
}

export fn upaa_session_take_dirty(session: *Session) bool {
    return session.takeDirty();
}

/// How many bytes the program has sent since the session started (#410).
export fn upaa_session_received(session: *Session) u64 {
    return session.received.load(.monotonic);
}

/// The shell's current directory. Returns its length; 0 if unknown or longer than cap.
export fn upaa_session_cwd(session: *Session, out: [*]u8, cap: usize) usize {
    return session.cwd(out[0..cap]);
}

/// The agent that the shell's ssh asks for keys (#806). Returns its length, 0 without one.
export fn upaa_session_ssh_agent(session: *Session, out: [*]u8, cap: usize) usize {
    return session.sshAgent(out[0..cap]);
}

/// Writes a line of upaa's own under the line of the command that runs (#806). Returns whether it could.
export fn upaa_session_warn(session: *Session, line: [*]const u8, len: usize) bool {
    return session.warn(line[0..len]);
}

/// The shell's process ID, which the upaa command names a pane by (#65).
export fn upaa_session_pid(session: *Session) i32 {
    return session.pty.child;
}

/// The process ID of the program in the terminal's foreground when it is not the shell, -1 while the shell has the
/// terminal. Claude Code names its status file by it (#72).
export fn upaa_session_foreground(session: *Session) i32 {
    return session.pty.foreground() orelse -1;
}

/// The program in the terminal's foreground when it is not the shell. Returns its name's length (0 if the name cannot
/// be read), -1 while the shell has the terminal.
export fn upaa_session_running(session: *Session, out: [*]u8, cap: usize) isize {
    return session.running(out[0..cap]);
}

/// Whether the terminal hides what is typed, as while a program asks for a password (#374).
export fn upaa_session_hides_input(session: *Session) bool {
    return session.pty.hidesInput();
}

/// Whether the shell waits for a command at its prompt (#405).
export fn upaa_session_at_prompt(session: *Session) bool {
    return session.pty.atPrompt();
}

/// The programs on the terminal other than the shell, in the foreground, background or stopped: each name followed by
/// '\n', empty if it cannot be read. Returns the length written; names beyond cap are left out.
export fn upaa_session_programs(session: *Session, out: [*]u8, cap: usize) usize {
    return session.programs(out[0..cap]);
}

/// The title the program set (UTF-8). Returns the full length (0 if none); anything beyond cap is truncated.
export fn upaa_session_title(session: *Session, out: [*]u8, cap: usize) usize {
    return session.title(out[0..cap]);
}

/// Returns the full length; anything beyond cap is truncated. Returns -1 on failure.
export fn upaa_session_plain_text(session: *Session, out: [*]u8, cap: usize) isize {
    return @intCast(session.plainText(out[0..cap]) orelse return -1);
}

/// The text printed since the last call, as VT sequences, for the links panel (Session.newText). Returns how many bytes
/// it wrote; if more than cap, the start is left out.
export fn upaa_session_new_text(session: *Session, out: [*]u8, cap: usize) usize {
    return session.newText(out[0..cap]);
}

/// The end of the screen and the scrollback as VT sequences, for a closed tab opened again (Session.history). Returns how
/// many bytes it wrote, whole lines from the end that fit in cap.
export fn upaa_session_history(session: *Session, out: [*]u8, cap: usize) usize {
    return session.history(out[0..cap]);
}

/// What the shell's last command printed, into out. false without one (Session.lastOutput).
export fn upaa_session_output(session: *Session, out: *Session.Output) bool {
    out.* = session.lastOutput() orelse return false;
    return true;
}

/// What the command that runs has printed so far, into out. false without one (Session.outputSoFar).
export fn upaa_session_output_so_far(session: *Session, out: *Session.Output) bool {
    out.* = session.outputSoFar() orelse return false;
    return true;
}

/// The text of the output with this id. Returns the full length (0 when there is no longer one); anything beyond cap is
/// truncated.
export fn upaa_session_output_text(session: *Session, id: u64, out: [*]u8, cap: usize) usize {
    return session.outputText(id, out[0..cap]);
}

/// What was typed for the command that printed it, or its start. Returns the full length as upaa_session_output_text.
export fn upaa_session_output_command(session: *Session, id: u64, out: [*]u8, cap: usize) usize {
    return session.outputCommand(id, out[0..cap]);
}

// Rendering

/// A font and its glyph atlas, for every renderer that draws with it. null if the font cannot be found.
export fn upaa_font_new(font_name: [*:0]const u8, font_size_px: f64) ?*Renderer.Font {
    return Renderer.Font.create(font_name, font_size_px) catch null;
}

/// Changes the font for every renderer drawing with it. Returns false, keeping the old font, if the new one cannot be found.
export fn upaa_font_set(font: *Renderer.Font, font_name: [*:0]const u8, font_size_px: f64) bool {
    font.set(font_name, font_size_px) catch return false;
    return true;
}

export fn upaa_font_free(font: *Renderer.Font) void {
    font.destroy();
}

export fn upaa_font_metrics(font: *Renderer.Font) Face.Metrics {
    return font.face.metrics;
}

/// Atlas image (1 byte per pixel, side upaa_font_atlas_size pixels).
export fn upaa_font_atlas_pixels(font: *Renderer.Font) [*]const u8 {
    return font.atlas.pixels.ptr;
}

/// The rows of the image that have glyphs.
export fn upaa_font_atlas_rows(font: *Renderer.Font) Atlas.Rows {
    return font.atlas.rows();
}

export fn upaa_font_atlas_size() u32 {
    return Atlas.size;
}

/// How many times the atlas has started over, which gives glyphs new places in it.
export fn upaa_font_atlas_clears(font: *Renderer.Font) u64 {
    return font.atlas.clears;
}

/// font must outlive the renderer. It starts without the mascot (upaa_renderer_set_mascot).
export fn upaa_renderer_new(font: *Renderer.Font) ?*Renderer {
    return Renderer.create(font) catch null;
}

export fn upaa_renderer_free(renderer: *Renderer) void {
    renderer.destroy();
}

/// Draws with another font from the next frame on, as when the pane moves to a screen of another scale. font must
/// outlive the renderer.
export fn upaa_renderer_set_font(renderer: *Renderer, font: *Renderer.Font) void {
    renderer.font = font;
}

/// Whether typing goes to the pane. Where it does not, the cursor is a hollow box (#313).
export fn upaa_renderer_set_focused(renderer: *Renderer, focused: bool) void {
    renderer.focused = focused;
}

/// Turns the mascot on (with its greeting) or off.
export fn upaa_renderer_set_mascot(renderer: *Renderer, on: bool) void {
    renderer.setMascot(on);
}

/// Something happened in the pane, so the mascot's idle loop goes on for a while longer.
export fn upaa_renderer_wake_mascot(renderer: *Renderer) void {
    renderer.wakeMascot();
}

/// The mascot says words (UTF-8, len bytes) in a bubble beside it for a while, opening its mouth (#262). Nothing when
/// the pane does not draw it.
export fn upaa_renderer_say_mascot(renderer: *Renderer, words: [*]const u8, len: usize) void {
    renderer.sayMascot(words[0..len]);
}

/// Plays the mascot's greeting again if the cell (col, row) is on it. Returns whether it was.
export fn upaa_renderer_poke_mascot(renderer: *Renderer, col: i32, row: i32) bool {
    return renderer.pokeMascot(col, row);
}

/// Writes the session's current screen to cells. cells may point directly into the Metal buffer's contents.
/// preedit is the text being composed with an input method.
export fn upaa_renderer_frame(renderer: *Renderer, session: *Session, preedit: *const Preedit, cells: [*]Cell, cap: usize) Frame.Info {
    return renderer.buildFrame(session, preedit.*, cells[0..cap]);
}

/// Writes the session's current screen to out as text in UTF-16, at most cap units, and where each cell's character
/// begins in it to starts, which has room for cells of them (ScreenText.read).
export fn upaa_renderer_screen_text(renderer: *Renderer, session: *Session, out: [*]u16, cap: usize, starts: [*]u32, cells: usize) ScreenText {
    return renderer.screenText(session, out[0..cap], starts[0..cells]);
}

/// The cell of the character at the byte at of preedit (Renderer.preeditCell). Returns false while the cursor is not in
/// view.
export fn upaa_renderer_preedit_cell(renderer: *const Renderer, preedit: *const Preedit, at: usize, col: *u16, row: *u16) bool {
    const cell = renderer.preeditCell(preedit.*, at) orelse return false;
    col.* = @intCast(cell % renderer.cols);
    row.* = @intCast(cell / renderer.cols);
    return true;
}

