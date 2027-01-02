//! One terminal: bundles the PTY, the read thread, and the libghostty-vt terminal.
//!
//! Always take the mutex before touching the terminal. The libghostty-vt terminal is not thread-safe,
//! and it is touched from both the read thread (which writes PTY output) and the caller's thread (resize, drawing).
const Session = @This();

const std = @import("std");
const c = @import("posix");
const vt = @import("ghostty");
const Pty = @import("Pty.zig");
const Outbox = @import("Outbox.zig");
const TypedEcho = @import("TypedEcho.zig");
const ShellCommand = @import("ShellCommand.zig");
const OutputMarks = @import("OutputMarks.zig");
const keymap = @import("keymap.zig");
const Config = @import("../Config.zig");
const clock = @import("../clock.zig");
pub const Callbacks = @import("Callbacks.zig").Callbacks;
pub const KeyEvent = @import("KeyEvent.zig").KeyEvent;
pub const Match = @import("Match.zig").Match;
pub const Need = @import("Need.zig").Need;
pub const Output = @import("Output.zig").Output;
pub const StartFailure = @import("StartFailure.zig").StartFailure;
pub const PasteResult = @import("PasteResult.zig").PasteResult;
pub const Pointer = @import("Pointer.zig").Pointer;
pub const Progress = @import("Progress.zig").Progress;
pub const Status = @import("Status.zig").Status;
pub const Update = @import("Update.zig").Update;

const alloc = std.heap.c_allocator;

pty: Pty,
outbox: Outbox = .{},
/// The last line typed for the user, while the terminal shows it too. Read and written with the mutex held.
typed_echo: TypedEcho = .{},
/// Whose what the library writes to the program now is: its own answers, or a paste. Read and written with the mutex held.
sender: Outbox.Sender = .terminal,
terminal: vt.GhosttyTerminal,
key_encoder: vt.GhosttyKeyEncoder,
key_event: vt.GhosttyKeyEvent,
/// Interprets mouse presses and drags as text selection (clicks, double and triple clicks, autoscroll).
gesture: vt.GhosttySelectionGesture,
/// Encodes mouse events for programs that ask for them (vim with mouse=a, htop, ...).
mouse_encoder: vt.GhosttyMouseEncoder,
mouse_event: vt.GhosttyMouseEvent,
mutex: std.c.pthread_mutex_t = .{},
thread: std.Thread,
/// Pipe to the read thread. A byte written to it wakes poll, to stop the thread (wake_stop), to have it watch for room
/// for what waits in outbox (wake_send), or to have it compress the scrollback again (wake_read).
wake_pipe: [2]c_int,
/// Calls on_wakeup only when the screen change has not been reported yet. takeDirty resets it.
dirty: std.atomic.Value(bool) = .init(false),
/// The program printed since the last call of newText, which has nothing to read otherwise. Set at first, for the
/// screen a session starts with.
printed: std.atomic.Value(bool) = .init(true),
/// How many bytes the program has sent, so the app can tell one that goes on from one gone silent (#410).
received: std.atomic.Value(u64) = .init(0),
callbacks: Callbacks,
/// The find bar's search through the screen and the scrollback. null while the find bar is closed.
search: vt.GhosttySearch = null,
/// The process IDs of the shell's jobs, in the background or stopped, as upaa's zsh and fish startup files report
/// them at each prompt with OSC 7385;jobs=key;pid,pid,...: job_pids[0..job_count]. job_count is -1 until the shell
/// reports, as bash never does, while a command runs, as the startup files report then, and when they do not fit.
/// Both are read and written with the mutex held.
job_pids: [max_job_pids]c.pid_t = undefined,
job_count: i32 = -1,
/// The top of the screen at the last call of newText, followed as it scrolls up into the scrollback.
link_mark: vt.GhosttyTrackedGridRef = null,
/// The web address under the pointer while Cmd is held (underlineLink), which the screen underlines.
underlined_link: ?Match = null,
/// Whether setColors last gave the colors of dark mode, for a program that asks (onColorScheme). null until it is
/// called. Read and written with the mutex held.
dark: ?bool = null,
/// When the program began to hold the screen (onRenderHold, clock.nowMs). null while it does not. Read and written
/// with the mutex held.
hold_started_ms: ?u64 = null,
/// Where onWritePty keeps the library's answer to a refused clipboard read, while onClipboardRead asks for it.
refusal: ?*Refusal = null,
/// The empty answer to the clipboard read (OSC 52) the user is asked about, kept back from the program until
/// answerClipboardRead; null when no read waits.
unanswered_read: ?Refusal = null,
/// The text of a paste to a program that takes pastes as events (mode 5522), until it fetches the text
/// (onClipboardRead) or the next paste. Owned.
pasted: ?[]u8 = null,
/// A program reported what it is doing (OSC 7501) since the shell's last prompt, so the next prompt takes the report
/// off (onSemanticPrompt). Written from inside libghostty-vt, with the mutex held.
reported: bool = false,
/// The command the shell runs, with zsh and fish. Read and written with the mutex held.
command: ShellCommand,
/// What the last such command printed (#702). Read and written with the mutex held.
output: OutputMarks = .{},

pub const Options = struct {
    size: Pty.Size,
    /// null means the login shell.
    command: ?[*:0]const u8 = null,
    /// Directory to start in. null means the home directory for the login shell, the current one for a command.
    cwd: ?[*:0]const u8 = null,
    /// upaa's startup files for the login shell, as for Pty.spawn.
    integration_dir: ?[*:0]const u8 = null,
    /// Output to show before the shell's, as VT sequences: the screen of a closed tab opened again (history).
    screen: []const u8 = "",
    callbacks: Callbacks = .{},
};

// Its methods and callbacks, by role in files of their own.
pub const find = @import("session/search.zig").find;
pub const findNext = @import("session/search.zig").findNext;
pub const findCount = @import("session/search.zig").findCount;
pub const matchesInView = @import("session/search.zig").matchesInView;
pub const searchScrollback = @import("session/search.zig").searchScrollback;
pub const plainText = @import("session/text.zig").plainText;
pub const newText = @import("session/text.zig").newText;
pub const history = @import("session/text.zig").history;
pub const format = @import("session/text.zig").format;
pub const selectionText = @import("session/selection.zig").selectionText;
pub const selectCells = @import("session/selection.zig").selectCells;
pub const selectAll = @import("session/selection.zig").selectAll;
pub const selectNone = @import("session/selection.zig").selectNone;
pub const hasSelection = @import("session/selection.zig").hasSelection;
pub const lookUpAt = @import("session/selection.zig").lookUpAt;
pub const wordAt = @import("session/selection.zig").wordAt;
pub const select = @import("session/selection.zig").select;
pub const lastOutput = @import("session/output.zig").lastOutput;
pub const outputSoFar = @import("session/output.zig").outputSoFar;
pub const outputText = @import("session/output.zig").outputText;
pub const outputCommand = @import("session/output.zig").outputCommand;
const writeOutput = @import("session/output.zig").writeOutput;
const outputResized = @import("session/output.zig").outputResized;
pub const warn = @import("session/warning.zig").warn;
pub const linkAt = @import("session/links.zig").linkAt;
pub const underlineLink = @import("session/links.zig").underlineLink;
pub const paste = @import("session/clipboard.zig").paste;
pub const answerClipboardRead = @import("session/clipboard.zig").answerClipboardRead;
pub const onClipboardRead = @import("session/clipboard.zig").onClipboardRead;
const onClipboardWrite = @import("session/clipboard.zig").onClipboardWrite;
const Refusal = @import("session/clipboard.zig").Refusal;
pub const xtversion = @import("session/reports.zig").xtversion;
const onTitleChanged = @import("session/reports.zig").onTitleChanged;
const onBell = @import("session/reports.zig").onBell;
const onNotification = @import("session/reports.zig").onNotification;
const onProgress = @import("session/reports.zig").onProgress;
const onProgramStatus = @import("session/reports.zig").onProgramStatus;
const onSemanticPrompt = @import("session/reports.zig").onSemanticPrompt;
const onDeviceAttributes = @import("session/reports.zig").onDeviceAttributes;
const onXtversion = @import("session/reports.zig").onXtversion;
const onColorScheme = @import("session/reports.zig").onColorScheme;
const onSize = @import("session/reports.zig").onSize;
pub const parseJobs = @import("session/commands.zig").parseJobs;
pub const sshAgent = @import("session/commands.zig").sshAgent;
const max_job_pids = @import("session/commands.zig").max_job_pids;
const jobs_sequence_max = @import("session/commands.zig").jobs_sequence_max;
const onUnknownSequence = @import("session/commands.zig").onUnknownSequence;

/// A Kitty image storage limit of 0 turns the Kitty graphics protocol off in libghostty-vt.
const kitty_images_off: u64 = 0;

pub fn create(opts: Options) !*Session {
    const self = try alloc.create(Session);
    errdefer alloc.destroy(self);

    var terminal: vt.GhosttyTerminal = null;
    if (vt.ghostty_terminal_new(null, &terminal, opts.size.cols, opts.size.rows) != vt.GHOSTTY_SUCCESS)
        return error.TerminalFailed;
    errdefer vt.ghostty_terminal_free(terminal);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_USERDATA, self);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_WRITE_PTY, @ptrCast(&onWritePty));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, @ptrCast(&onTitleChanged));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_BELL, @ptrCast(&onBell));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE, @ptrCast(&onClipboardWrite));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ, @ptrCast(&onClipboardRead));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_DESKTOP_NOTIFICATION, @ptrCast(&onNotification));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_PROGRESS_REPORT, @ptrCast(&onProgress));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_DEVICE_ATTRIBUTES, @ptrCast(&onDeviceAttributes));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_XTVERSION, @ptrCast(&onXtversion));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, @ptrCast(&onColorScheme));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SIZE, @ptrCast(&onSize));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_UNKNOWN_SEQUENCE, @ptrCast(&onUnknownSequence));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_RENDER_HOLD, @ptrCast(&onRenderHold));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS, @ptrCast(&onProgramStatus));
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, @ptrCast(&onSemanticPrompt));
    var unknown_max: usize = @max(jobs_sequence_max, ShellCommand.sequence_max);
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_UNKNOWN_MAX_BYTES, &unknown_max);
    // The library default (10,000 bytes) keeps only a few hundred lines of scrollback.
    var scrollback: usize = 10 * 1024 * 1024;
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &scrollback);
    // upaa does not draw Kitty graphics, so the protocol is off: a program that asks is not told yes and falls back to
    // text, and no image it sends is kept unseen (#351).
    var kitty_image_storage: u64 = kitty_images_off;
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &kitty_image_storage);
    // An emoji of several characters is one of two cells, as Claude Code counts it and Ghostty shows it, also after a reset
    // (#698). Otherwise a family takes six cells.
    const clusters: vt.GhosttyTerminalModeConfig = .{ .mode = vt.GHOSTTY_MODE_GRAPHEME_CLUSTER, .value = true };
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &clusters);
    // Before the shell starts, so that its first prompt comes below.
    vt.ghostty_terminal_vt_write(terminal, opts.screen.ptr, opts.screen.len);

    var key_encoder: vt.GhosttyKeyEncoder = null;
    if (vt.ghostty_key_encoder_new(null, &key_encoder) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_key_encoder_free(key_encoder);
    var key_event: vt.GhosttyKeyEvent = null;
    if (vt.ghostty_key_event_new(null, &key_event) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_key_event_free(key_event);

    var gesture: vt.GhosttySelectionGesture = null;
    if (vt.ghostty_selection_gesture_new(null, &gesture) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_selection_gesture_free(gesture, terminal);

    var mouse_encoder: vt.GhosttyMouseEncoder = null;
    if (vt.ghostty_mouse_encoder_new(null, &mouse_encoder) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_mouse_encoder_free(mouse_encoder);
    // Report motion only when the pointer moves to another cell, as xterm does.
    var track_last_cell = true;
    _ = vt.ghostty_mouse_encoder_set(mouse_encoder, vt.GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL, &track_last_cell);
    var mouse_event: vt.GhosttyMouseEvent = null;
    if (vt.ghostty_mouse_event_new(null, &mouse_event) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_mouse_event_free(mouse_event);

    var wake_pipe: [2]c_int = undefined;
    if (c.pipe(&wake_pipe) != 0) return if (std.c._errno().* == c.EMFILE) error.TooManyFiles else error.PipeFailed;
    errdefer for (wake_pipe) |fd| {
        _ = c.close(fd);
    };

    const command: ShellCommand = .{ .key = ShellCommand.newKey() };
    const pty = try Pty.spawn(opts.command, opts.cwd, opts.size, opts.integration_dir, &command.key);
    errdefer pty.deinit();

    self.* = .{
        .pty = pty,
        .terminal = terminal,
        .key_encoder = key_encoder,
        .key_event = key_event,
        .gesture = gesture,
        .mouse_encoder = mouse_encoder,
        .mouse_event = mouse_event,
        .thread = undefined,
        .wake_pipe = wake_pipe,
        .callbacks = opts.callbacks,
        .command = command,
    };
    self.thread = try std.Thread.spawn(.{}, readLoop, .{self});
    return self;
}

pub fn destroy(self: *Session) void {
    self.wake(wake_stop);
    self.thread.join();
    self.pty.deinit();
    self.outbox.deinit();
    self.typed_echo.deinit();
    for (self.wake_pipe) |fd| _ = c.close(fd);
    vt.ghostty_search_free(self.search);
    vt.ghostty_tracked_grid_ref_free(self.link_mark);
    self.output.deinit();
    vt.ghostty_mouse_event_free(self.mouse_event);
    vt.ghostty_mouse_encoder_free(self.mouse_encoder);
    vt.ghostty_selection_gesture_free(self.gesture, self.terminal);
    vt.ghostty_key_event_free(self.key_event);
    vt.ghostty_key_encoder_free(self.key_encoder);
    vt.ghostty_terminal_free(self.terminal);
    if (self.pasted) |text| alloc.free(text);
    alloc.destroy(self);
}

/// Input to the child process (e.g. bytes encoding a key press).
pub fn write(self: *Session, bytes: []const u8) void {
    // Typing brings the view back to the live screen if it was scrolled into the scrollback.
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM, .value = .{ .delta = 0 } });
    // A whole line for the shell is typed for the user, who types a key at a time.
    if (self.pty.edits_lines and bytes.len > 1 and bytes[bytes.len - 1] == '\r' and
        self.pty.foreground() == null and self.pty.echoes())
    {
        self.lock();
        defer self.unlock();
        self.typed_echo.expect(bytes);
    }
    self.send(.user, bytes);
}

/// Sends bytes to the program without waiting for it to read them.
pub fn send(self: *Session, sender: Outbox.Sender, bytes: []const u8) void {
    if (self.outbox.send(self.pty, sender, bytes)) self.wake(wake_send);
}

const wake_stop = 's';
const wake_send = 'w';
pub const wake_read = 'r';

pub fn wake(self: *Session, why: u8) void {
    _ = c.write(self.wake_pipe[1], &why, 1);
}

/// Moves the view through the scrollback. Up is a negative delta.
pub fn scroll(self: *Session, behavior: vt.GhosttyTerminalScrollViewport) void {
    self.lock();
    defer self.unlock();
    _ = vt.ghostty_terminal_scroll_viewport(self.terminal, behavior);
}

/// The up and down keys, as the program asked the cursor keys to be sent (DECCKM): normal, then application.
const up_keys = [_][]const u8{ "\x1b[A", "\x1bOA" };
const down_keys = [_][]const u8{ "\x1b[B", "\x1bOB" };

/// Turns the wheel by rows (up is negative). It moves the view through the scrollback, except on the alternate
/// screen, which has none: there a program that does not ask for the mouse (less, man, a pager) gets an up or down
/// key for each row, as in Ghostty (#310), unless it turned that off (alternate scroll, DEC mode 1007, which
/// libghostty-vt starts with on).
pub fn wheel(self: *Session, rows: isize) void {
    const keys = self.wheelKeys(if (rows < 0) &up_keys else &down_keys) orelse
        return self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA, .value = .{ .delta = rows } });
    for (0..@abs(rows)) |_| self.send(.user, keys);
}

/// The one of keys (normal, application) to send for a row of the wheel, or null when the wheel scrolls the view.
fn wheelKeys(self: *Session, keys: *const [2][]const u8) ?[]const u8 {
    self.lock();
    defer self.unlock();
    if (self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN) != vt.GHOSTTY_TERMINAL_SCREEN_ALTERNATE or
        self.get(bool, vt.GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING)) return null;
    if (!self.mode(vt.GHOSTTY_MODE_MOUSE_ALTERNATE_SCROLL)) return null;
    return keys[@intFromBool(self.mode(vt.GHOSTTY_MODE_CURSOR_KEYS))];
}

/// Whether the terminal mode is on. The caller holds the lock.
pub fn mode(self: *Session, which: vt.GhosttyMode) bool {
    var config: vt.GhosttyTerminalModeConfig = .{ .mode = which, .value = false };
    _ = vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_MODE, &config);
    return config.value;
}

/// What the terminal gives for data (GHOSTTY_TERMINAL_DATA_*), as the type its header names for it; zero if it gives
/// nothing. The caller holds the lock.
pub fn get(self: *Session, comptime T: type, data: vt.GhosttyTerminalData) T {
    var value = std.mem.zeroes(T);
    _ = vt.ghostty_terminal_get(self.terminal, data, &value);
    return value;
}

/// Moves the cursor home, erases the screen (ED 2), then the scrollback (ED 3).
const erase_all = "\x1b[H\x1b[2J" ++ erase_scrollback;
/// Erases the scrollback (ED 3).
const erase_scrollback = "\x1b[3J";
/// Form feed (Ctrl-L), which has a shell clear its screen and draw its prompt again.
const form_feed = 0x0C;

/// Erases the screen and the scrollback (Cmd-K, #264). At a prompt marked by OSC 133 it erases everything and has the
/// shell draw its prompt again. Elsewhere, as at bash's prompt, which is not marked, it takes away only the rows above
/// the cursor, as Ghostty does, so the cursor's row (the prompt) moves to the top and stays (#275). Does nothing on the
/// alternate screen, where a full-screen program draws everything, or while a sequence from the program is only partly
/// read, which the erase would break; returns whether it erased. With erase false it only says whether it would, for
/// the menu.
pub fn clear(self: *Session, erase: bool) bool {
    var at_prompt = false;
    {
        // Checked and written under one lock, so the read thread cannot feed part of a sequence in between.
        self.lock();
        defer self.unlock();
        if (self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN) != vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY or
            !self.get(bool, vt.GHOSTTY_TERMINAL_DATA_VT_GROUND)) return false;
        if (!erase) return true;
        at_prompt = self.get(bool, vt.GHOSTTY_TERMINAL_DATA_CURSOR_AT_PROMPT);
        if (at_prompt) {
            vt.ghostty_terminal_vt_write(self.terminal, erase_all.ptr, erase_all.len);
        } else {
            const cursor_y = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_Y);
            // Scrolls the rows above the cursor away (SU) and moves the cursor up with its row (CUU), then erases the
            // scrollback, where SU may have put them. Under a scrolling region a program set on this screen (DECSTBM),
            // both stay in the region, so only its rows above the cursor go; libghostty-vt 1.1 has no call to erase
            // rows as Ghostty does, and the rows outside are the program's, such as a progress bar.
            var buf: [32]u8 = undefined;
            const up = if (cursor_y == 0) "" else std.fmt.bufPrint(&buf, "\x1b[{d}S\x1b[{d}A", .{ cursor_y, cursor_y }) catch unreachable;
            vt.ghostty_terminal_vt_write(self.terminal, up.ptr, up.len);
            vt.ghostty_terminal_vt_write(self.terminal, erase_scrollback.ptr, erase_scrollback.len);
        }
    }
    self.changed();
    if (at_prompt) self.send(.user, &.{form_feed});
    return true;
}

/// Turns a key press into bytes matching the terminal's current mode (e.g. cursor key mode), and sends them to the child process.
pub fn key(self: *Session, event: KeyEvent) void {
    var buf: [128]u8 = undefined;
    var len: usize = 0;
    {
        self.lock();
        defer self.unlock();

        const text_len = if (event.text == null) 0 else event.text_len;
        // For keys that produce a character, Shift and Option are already used to make that character, unless Option
        // types as Alt.
        const used: u8 = KeyEvent.Mods.shift | @as(u8, if (event.option_as_alt) 0 else KeyEvent.Mods.alt);
        const consumed: u8 = if (text_len > 0) event.mods & used else 0;

        const ev = self.key_event;
        _ = vt.ghostty_key_event_set_action(ev, @intFromEnum(event.action));
        _ = vt.ghostty_key_event_set_key(ev, keymap.fromMacKeyCode(event.key_code));
        _ = vt.ghostty_key_event_set_mods(ev, event.mods);
        _ = vt.ghostty_key_event_set_consumed_mods(ev, consumed);
        _ = vt.ghostty_key_event_set_unshifted_codepoint(ev, event.unshifted_codepoint);
        _ = vt.ghostty_key_event_set_composing(ev, false);
        _ = vt.ghostty_key_event_set_utf8(ev, .{ .ptr = event.text, .len = text_len });

        _ = vt.ghostty_key_encoder_set_from_terminal(self.key_encoder, self.terminal);
        // The terminal's state turns option-as-alt off, so it is set after.
        const option_as_alt: vt.GhosttyOptionAsAlt = if (event.option_as_alt) vt.GHOSTTY_OPTION_AS_ALT_TRUE else vt.GHOSTTY_OPTION_AS_ALT_FALSE;
        _ = vt.ghostty_key_encoder_set(self.key_encoder, vt.GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &option_as_alt);
        if (vt.ghostty_key_encoder_encode(self.key_encoder, ev, &buf, buf.len, &len) != vt.GHOSTTY_SUCCESS) return;
    }
    if (len > 0) self.write(buf[0..len]);
}

pub fn resize(self: *Session, size: Pty.Size, cell_width_px: u32, cell_height_px: u32) void {
    self.lock();
    defer self.unlock();
    _ = vt.ghostty_terminal_resize(self.terminal, size.cols, size.rows, cell_width_px, cell_height_px);
    self.outputResized();
    self.pty.resize(size);
}

/// What a program hears when the colors switch to dark or light mode, the report the library answers CSI ? 996 n with.
const color_scheme_report = .{ .dark = "\x1b[?997;1n", .light = "\x1b[?997;2n" };

/// Sets the default colors for light or dark mode (Config.applyColors), and tells a program that asked to hear of a
/// switch between the two (DEC mode 2031, as Neovim 0.11 sets) when this is one (#317).
pub fn setColors(self: *Session, config: *const Config, dark: bool) void {
    const tell = tell: {
        self.lock();
        defer self.unlock();
        config.applyColors(self.terminal, dark);
        if (self.dark) |was| if (was == dark) break :tell false;
        self.dark = dark;
        break :tell self.mode(vt.GHOSTTY_MODE_REPORT_COLOR_SCHEME);
    };
    if (tell) self.send(.terminal, if (dark) color_scheme_report.dark else color_scheme_report.light);
}

/// True if the screen changed since the previous call. Resets so that the next on_wakeup is received.
pub fn takeDirty(self: *Session) bool {
    return self.dirty.swap(false, .acq_rel);
}

/// Syncs the render state with the current screen, and writes the find bar's matches in view to matches (as many as
/// fit). While the program holds the screen (holdLeft), the render state stays as it is. Holds the lock only while
/// touching the terminal. null on failure.
pub fn updateRenderState(self: *Session, state: vt.GhosttyRenderState, matches: []Match) ?Update {
    var update: Update = .{};
    {
        self.lock();
        defer self.unlock();
        update.hold_ms = self.holdLeft(state);
        if (update.hold_ms == 0 and vt.ghostty_render_state_begin_update(state, self.terminal) != vt.GHOSTTY_SUCCESS) return null;
        if (self.search != null) update.matches = self.matchesInView(matches);
        update.link = self.underlined_link;
        update.scrollbar = self.get(vt.GhosttyTerminalScrollbar, vt.GHOSTTY_TERMINAL_DATA_SCROLLBAR);
    }
    if (vt.ghostty_render_state_end_update(state) != vt.GHOSTTY_SUCCESS) return null;
    if (self.search != null) update.searching = self.searchScrollback();
    return update;
}

/// The longest a program holds the screen, as in Ghostty. After it the screen follows the program again, so one that
/// crashed or forgot to let go does not freeze it.
pub const hold_limit_ms = 1000;

/// Milliseconds for which state still keeps the screen it has: a program that draws a screen in several steps asks
/// that the last finished one stays until the next is whole (synchronized output, mode 2026), and libghostty-vt's
/// render state would take the half-drawn one (#311). 0 when state should follow the terminal: nothing holds the
/// screen, state has no screen yet to keep, or the hold has lasted hold_limit_ms, which ends it. Called with the
/// mutex held.
fn holdLeft(self: *Session, state: vt.GhosttyRenderState) u32 {
    const held_ms = clock.nowMs() -| (self.hold_started_ms orelse return 0);
    var cols: u16 = 0;
    _ = vt.ghostty_render_state_get(state, vt.GHOSTTY_RENDER_STATE_DATA_COLS, &cols);
    if (cols == 0) return 0;
    if (held_ms < hold_limit_ms) return @intCast(hold_limit_ms - held_ms);
    // The library does not tell onRenderHold about a mode set from here.
    var sync: vt.GhosttyTerminalModeConfig = .{ .mode = vt.GHOSTTY_MODE_SYNCHRONIZED_OUTPUT, .value = false };
    _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_MODE, &sync);
    self.hold_started_ms = null;
    return 0;
}

/// Whether the program asked for mouse events (vim with mouse=a, htop, ...). If so, clicks, movement and the wheel go to
/// reportMouse instead of selection and scrolling, unless Shift is held.
pub fn wantsMouse(self: *Session) bool {
    self.lock();
    defer self.unlock();
    return self.get(bool, vt.GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING);
}

/// The shell's current directory, copied into out. Returns its length; 0 if unknown or longer than out.
pub fn cwd(self: *Session, out: []u8) usize {
    return (self.pty.cwd(out) orelse return 0).len;
}

/// The program running in the foreground other than the shell, as Pty.running. Returns its name's length, -1 if none.
pub fn running(self: *Session, out: []u8) isize {
    return @intCast((self.pty.running(out) orelse return -1).len);
}

/// The programs that closing the session would end, each name followed by '\n' (empty when it cannot be read): the
/// one in the foreground, or else the shell's jobs. A shell that reports its jobs (zsh or fish with upaa's startup files)
/// gives one empty name for each of their processes that has not ended, also when it ended after the last prompt
/// (#129); for any other, they are the processes on the terminal, as Pty.programs. Returns the length written.
pub fn programs(self: *Session, out: []u8) usize {
    if (out.len == 0) return 0;
    if (self.pty.running(out[0 .. out.len - 1])) |name| {
        out[name.len] = '\n';
        return name.len + 1;
    }
    var pids: [max_job_pids]c.pid_t = undefined;
    self.lock();
    const count = self.job_count;
    if (count > 0) @memcpy(pids[0..@intCast(count)], self.job_pids[0..@intCast(count)]);
    self.unlock();
    if (count < 0) return self.pty.programs(out);
    var n: usize = 0;
    for (pids[0..@intCast(count)]) |pid| {
        if (n == out.len) break;
        if (!self.pty.job(pid)) continue;
        out[n] = '\n';
        n += 1;
    }
    return n;
}

/// The title the program set (UTF-8), copied into out. Returns the full length; 0 if none was set.
pub fn title(self: *Session, out: []u8) usize {
    self.lock();
    defer self.unlock();
    var text: vt.GhosttyString = .{ .ptr = null, .len = 0 };
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_TITLE, &text) != vt.GHOSTTY_SUCCESS) return 0;
    const n = @min(text.len, out.len);
    if (n > 0) @memcpy(out[0..n], text.ptr[0..n]);
    return text.len;
}

/// Sends a mouse event to the program in the format and mode it asked for: the pointer's movement only when it
/// asked for that, and once for each cell. A wheel step is a press of button 4 to 7.
pub fn reportMouse(self: *Session, p: Pointer) void {
    var buf: [64]u8 = undefined;
    var len: usize = 0;
    {
        self.lock();
        defer self.unlock();

        const ev = self.mouse_event;
        _ = vt.ghostty_mouse_event_set_action(ev, switch (p.kind) {
            .press => vt.GHOSTTY_MOUSE_ACTION_PRESS,
            .release => vt.GHOSTTY_MOUSE_ACTION_RELEASE,
            .drag, .autoscroll, .extend => vt.GHOSTTY_MOUSE_ACTION_MOTION,
        });
        if (p.button == 0) _ = vt.ghostty_mouse_event_clear_button(ev) else _ = vt.ghostty_mouse_event_set_button(ev, p.button);
        _ = vt.ghostty_mouse_event_set_mods(ev, p.mods);
        _ = vt.ghostty_mouse_event_set_position(ev, .{ .x = @floatCast(p.x), .y = @floatCast(p.y) });

        var size = std.mem.zeroes(vt.GhosttyMouseEncoderSize);
        size.size = @sizeOf(vt.GhosttyMouseEncoderSize);
        size.screen_width = p.screen_width;
        size.screen_height = p.screen_height;
        size.cell_width = p.cell_width;
        size.cell_height = p.cell_height;
        size.padding_top = p.padding_top;
        size.padding_bottom = p.padding_bottom;
        size.padding_left = p.padding_left;
        size.padding_right = p.padding_right;
        var pressed = p.button != 0 and p.kind != .release;
        _ = vt.ghostty_mouse_encoder_set_from_terminal(self.mouse_encoder, self.terminal);
        _ = vt.ghostty_mouse_encoder_set(self.mouse_encoder, vt.GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size);
        _ = vt.ghostty_mouse_encoder_set(self.mouse_encoder, vt.GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed);
        if (vt.ghostty_mouse_encoder_encode(self.mouse_encoder, ev, &buf, buf.len, &len) != vt.GHOSTTY_SUCCESS) return;
    }
    if (len > 0) self.send(.user, buf[0..len]);
}

/// Tells the program that the pane took the keyboard or gave it up (CSI I, CSI O), if it asked to be told (DEC mode
/// 1004), as Vim and Neovim do to read again the files changed outside them, and tmux with focus-events.
pub fn reportFocus(self: *Session, gained: bool) void {
    {
        self.lock();
        defer self.unlock();
        if (!self.mode(vt.GHOSTTY_MODE_FOCUS_EVENT)) return;
    }
    var buf: [8]u8 = undefined;
    var len: usize = 0;
    const event: vt.GhosttyFocusEvent = if (gained) vt.GHOSTTY_FOCUS_GAINED else vt.GHOSTTY_FOCUS_LOST;
    if (vt.ghostty_focus_encode(event, &buf, buf.len, &len) != vt.GHOSTTY_SUCCESS) return;
    self.send(.user, buf[0..len]);
}

pub fn lock(self: *Session) void {
    _ = std.c.pthread_mutex_lock(&self.mutex);
}

pub fn unlock(self: *Session) void {
    _ = std.c.pthread_mutex_unlock(&self.mutex);
}

/// Writes directly to the terminal and signals that the screen changed.
pub fn feed(self: *Session, bytes: []const u8) void {
    self.lock();
    self.writeOutput(bytes);
    self.unlock();
    self.changed();
}

/// Signals that the screen changed.
pub fn changed(self: *Session) void {
    self.printed.store(true, .release);

    if (!self.dirty.swap(true, .acq_rel)) {
        if (self.callbacks.on_wakeup) |f| f(self.callbacks.userdata);
    }
}

/// How long after the last output, or after it was read (history), the scrollback is compressed. Longer than the pauses
/// of a program that is still printing, so that it does not wait for the lock.
const compress_after_ms = 5_000;
/// The pause between two parts, so that a key or a frame that waits for the lock gets it.
const compress_pause_ms = 1;

/// Compresses a part of the scrollback, which reading it undoes. Returns whether there is more to do.
fn compress(self: *Session) bool {
    self.lock();
    defer self.unlock();
    var result: vt.GhosttyTerminalCompressionResult = undefined;
    if (vt.ghostty_terminal_compress(self.terminal, vt.GHOSTTY_TERMINAL_COMPRESSION_MODE_INCREMENTAL, &result) != vt.GHOSTTY_SUCCESS) return false;
    return result == vt.GHOSTTY_TERMINAL_COMPRESSION_RESULT_PENDING;
}

/// The output without a line typed for the user that the terminal showed.
fn withoutTypedEcho(self: *Session, output: []u8) []u8 {
    self.lock();
    defer self.unlock();
    if (self.typed_echo.shown.len == 0) return output;
    return self.typed_echo.takeFrom(output, self.pty.echoes());
}

fn readLoop(self: *Session) void {
    var buf: [64 * 1024]u8 = undefined;
    var fds = [_]c.struct_pollfd{
        .{ .fd = self.pty.master, .events = c.POLLIN, .revents = 0 },
        .{ .fd = self.wake_pipe[0], .events = c.POLLIN, .revents = 0 },
    };
    // Until the next part of the scrollback is compressed; forever once all of it is.
    var wait_ms: c_int = compress_after_ms;
    while (true) {
        fds[0].events = if (self.outbox.waiting() > 0) c.POLLIN | c.POLLOUT else c.POLLIN;
        const ready = c.poll(&fds, fds.len, wait_ms);
        if (ready < 0) {
            if (std.c._errno().* == c.EINTR) continue;
            break;
        }
        if (ready == 0) {
            wait_ms = if (self.compress()) compress_pause_ms else -1;
            continue;
        }
        if (fds[1].revents != 0) {
            const woken = c.read(self.wake_pipe[0], &buf, buf.len);
            if (woken <= 0 or std.mem.indexOfScalar(u8, buf[0..@intCast(woken)], wake_stop) != null) return;
            wait_ms = compress_after_ms;
        }
        if (fds[0].revents & c.POLLOUT != 0) self.outbox.flush(self.pty);
        if (fds[0].revents & ~@as(c_short, c.POLLOUT) == 0) continue;

        const n = c.read(self.pty.master, &buf, buf.len);
        if (n < 0 and (std.c._errno().* == c.EINTR or std.c._errno().* == c.EAGAIN)) continue;
        // When the child exits, read returns 0 or EIO.
        if (n <= 0) break;

        self.feed(self.withoutTypedEcho(buf[0..@intCast(n)]));
        // Once the screen has it, so that whoever sees this number and then reads the screen gets what it counts.
        _ = self.received.fetchAdd(@intCast(n), .monotonic);
        wait_ms = compress_after_ms;
    }
    if (self.callbacks.on_exit) |f| f(self.callbacks.userdata);
}

/// Bytes the terminal wants to send back to the program (e.g. replies to cursor position queries).
/// Called from inside ghostty_terminal_vt_write, so the mutex is already held.
fn onWritePty(_: vt.GhosttyTerminal, userdata: ?*anyopaque, data: [*c]const u8, len: usize) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (self.refusal) |held| {
        if (held.len + len <= held.bytes.len) {
            @memcpy(held.bytes[held.len..][0..len], data[0..len]);
            held.len += len;
            return;
        }
        // Longer than a refusal: nothing to keep back.
        self.send(.terminal, held.bytes[0..held.len]);
        held.len = 0;
        self.refusal = null;
    }
    self.send(self.sender, data[0..len]);
}

/// The program asks that the screen stays as it is (held) until it has drawn the next one, or lets it go: by itself,
/// with a full reset, or because the terminal was resized (holdLeft). Called from inside libghostty-vt, so the mutex
/// is already held.
fn onRenderHold(_: vt.GhosttyTerminal, userdata: ?*anyopaque, held: bool) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    self.hold_started_ms = if (held) clock.nowMs() else null;
}
