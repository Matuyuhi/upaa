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
const keymap = @import("keymap.zig");
const Config = @import("../Config.zig");
const clock = @import("../clock.zig");
const version = @import("../version.zig");

const alloc = std.heap.c_allocator;

pty: Pty,
outbox: Outbox = .{},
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
/// Pipe to the read thread. A byte written to it wakes poll, to stop the thread (wake_stop) or to have it watch for room
/// for what waits in outbox (wake_send).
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
/// them at each prompt with OSC 7385;jobs=pid,pid,...: job_pids[0..job_count]. job_count is -1 until the shell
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

pub const Callbacks = extern struct {
    userdata: ?*anyopaque = null,
    /// The screen changed. Called from the read thread.
    on_wakeup: ?*const fn (userdata: ?*anyopaque) callconv(.c) void = null,
    /// The child process exited. Called from the read thread.
    on_exit: ?*const fn (userdata: ?*anyopaque) callconv(.c) void = null,
    /// The program set the title (OSC 0 or 2). Called from the read thread with the lock held; read it with title().
    on_title: ?*const fn (userdata: ?*anyopaque) callconv(.c) void = null,
    /// The program rang the bell (BEL). Called from the read thread with the lock held.
    on_bell: ?*const fn (userdata: ?*anyopaque) callconv(.c) void = null,
    /// The program copied text (UTF-8) for the system clipboard, as onClipboardWrite tells. text is valid only during
    /// the call. Called from the read thread with the lock held.
    on_copy: ?*const fn (userdata: ?*anyopaque, text: [*]const u8, len: usize) callconv(.c) void = null,
    /// The program sent a notification (OSC 9, or OSC 777 with a title): its title, title_len 0 without one, and its
    /// body, in UTF-8, valid only during the call. Called from the read thread with the lock held.
    on_notify: ?*const fn (userdata: ?*anyopaque, title_ptr: ?[*]const u8, title_len: usize, body_ptr: ?[*]const u8, body_len: usize) callconv(.c) void = null,
    /// The program reported how far along it is (OSC 9;4): percent is 0 to 100, or -1 when it gave none. Called from the
    /// read thread with the lock held.
    on_progress: ?*const fn (userdata: ?*anyopaque, progress: Progress, percent: i8) callconv(.c) void = null,
    /// The program asks what the clipboard holds and waits (onClipboardRead): ask the user, then call
    /// answerClipboardRead. The next call comes only after that answer. Called from the read thread with the lock held.
    on_clipboard_read: ?*const fn (userdata: ?*anyopaque) callconv(.c) void = null,
    /// The program said what it is doing (OSC 7501), as Claude Code does (#350): its state, what it needs while
    /// blocked, its name and its one line for people (each len 0 without one), valid only during the call. clear takes
    /// the report off: the program's own, or the shell's next prompt. Called from the read thread with the lock held.
    on_status: ?*const fn (userdata: ?*anyopaque, status: Status, need: Need, app_ptr: ?[*]const u8, app_len: usize, message_ptr: ?[*]const u8, message_len: usize) callconv(.c) void = null,
};

/// What a program reports of its progress. Same values as UPAA_PROGRESS_* in Sources/CUpaaCore.
pub const Progress = enum(u8) { none, percent, failed, busy, paused };

/// What a program says it is doing (OSC 7501). Same values as UPAA_STATUS_* in Sources/CUpaaCore.
pub const Status = enum(u8) { idle, working, done, blocked, failed, clear };

/// What a blocked program needs from the user (OSC 7501). Same values as UPAA_NEED_* in Sources/CUpaaCore.
pub const Need = enum(u8) { unsaid, permission, answer, login };

/// One key press (release). Same layout as UpaaKeyEvent in Sources/CUpaaCore.
pub const KeyEvent = extern struct {
    /// macOS virtual key code.
    key_code: u16,
    action: Action,
    /// The sum of the Mods values.
    mods: u8 = 0,
    /// Character for the same key pressed without modifiers. 0 if unknown.
    unshifted_codepoint: u32 = 0,
    /// Text this key produces (UTF-8). null if none.
    text: ?[*]const u8 = null,
    text_len: usize = 0,
    /// Option types as Alt in this press (macos-option-as-alt, which Swift reads with the side of the Option key): text
    /// is the key's without Option, and the encoder puts ESC before it.
    option_as_alt: bool = false,

    pub const Action = enum(u8) { release = 0, press = 1, repeat = 2 };

    pub const Mods = struct {
        pub const shift = 1 << 0;
        pub const ctrl = 1 << 1;
        pub const alt = 1 << 2;
        pub const super = 1 << 3;
    };
};

/// A mouse event, for selecting text or for reporting to the program. Same layout as UpaaPointer in Sources/CUpaaCore.
pub const Pointer = extern struct {
    kind: Kind,
    /// GhosttyMouseButton (1 left, 2 right, 3 middle, 4 wheel up, 5 wheel down). Only used for reporting.
    button: u8 = 0,
    /// KeyEvent.Mods values added together. Only used for reporting.
    mods: u8 = 0,
    /// Option held: select a rectangle instead of running text.
    rectangle: bool = false,
    /// Position in drawable pixels from the top-left of the view.
    x: f64,
    y: f64,
    /// Monotonic event time, and the longest gap and distance between clicks that still count as a double or triple click.
    time_ns: u64 = 0,
    repeat_interval_ns: u64 = 0,
    repeat_distance: f64 = 0,
    cols: u32,
    rows: u32,
    cell_width: u32,
    cell_height: u32,
    padding_left: u32 = 0,
    padding_top: u32 = 0,
    padding_right: u32 = 0,
    padding_bottom: u32 = 0,
    /// Size of the whole view in pixels. Dragging past the top or bottom asks for autoscroll.
    screen_width: u32 = 0,
    screen_height: u32,

    pub const Kind = enum(u8) { press = 0, drag = 1, release = 2, autoscroll = 3 };
};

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
    var unknown_max: usize = jobs_sequence_max;
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_UNKNOWN_MAX_BYTES, &unknown_max);
    // The library default (10,000 bytes) keeps only a few hundred lines of scrollback.
    var scrollback: usize = 10 * 1024 * 1024;
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &scrollback);
    // upaa does not draw Kitty graphics, so the protocol is off: a program that asks is not told yes and falls back to
    // text, and no image it sends is kept unseen (#351).
    var kitty_image_storage: u64 = kitty_images_off;
    _ = vt.ghostty_terminal_set(terminal, vt.GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &kitty_image_storage);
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
    if (c.pipe(&wake_pipe) != 0) return error.PipeFailed;
    errdefer for (wake_pipe) |fd| {
        _ = c.close(fd);
    };

    const pty = try Pty.spawn(opts.command, opts.cwd, opts.size, opts.integration_dir);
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
    };
    self.thread = try std.Thread.spawn(.{}, readLoop, .{self});
    return self;
}

pub fn destroy(self: *Session) void {
    self.wake(wake_stop);
    self.thread.join();
    self.pty.deinit();
    self.outbox.deinit();
    for (self.wake_pipe) |fd| _ = c.close(fd);
    vt.ghostty_search_free(self.search);
    vt.ghostty_tracked_grid_ref_free(self.link_mark);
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
    self.send(.user, bytes);
}

/// Sends bytes to the program without waiting for it to read them.
fn send(self: *Session, sender: Outbox.Sender, bytes: []const u8) void {
    if (self.outbox.send(self.pty, sender, bytes)) self.wake(wake_send);
}

const wake_stop = 's';
const wake_send = 'w';

fn wake(self: *Session, why: u8) void {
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
fn mode(self: *Session, which: vt.GhosttyMode) bool {
    var config: vt.GhosttyTerminalModeConfig = .{ .mode = which, .value = false };
    _ = vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_MODE, &config);
    return config.value;
}

/// What the terminal gives for data (GHOSTTY_TERMINAL_DATA_*), as the type its header names for it; zero if it gives
/// nothing. The caller holds the lock.
fn get(self: *Session, comptime T: type, data: vt.GhosttyTerminalData) T {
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

/// A match of the find bar's search in view, from its first cell to its last, in viewport cells.
/// A match that runs over the top or bottom of the view is cut at the edge.
pub const Match = struct {
    start: vt.GhosttyPointCoordinate,
    end: vt.GhosttyPointCoordinate,
    /// The match that findNext moved to, which the find bar counts.
    selected: bool = false,
};

/// What updateRenderState found besides the screen.
pub const Update = struct {
    /// Matches written.
    matches: usize = 0,
    /// The web address to underline (underlineLink).
    link: ?Match = null,
    /// The search has more of the scrollback to go through, so the screen should be drawn again soon.
    searching: bool = false,
    /// The rows there are to scroll through, the row at the top of the view, and the rows in view, for the scroller.
    scrollbar: vt.GhosttyTerminalScrollbar = .{ .total = 0, .offset = 0, .len = 0 },
    /// Milliseconds until the program has held the screen for as long as it may (holdLeft), when the screen should be
    /// drawn again. 0 while it does not hold it.
    hold_ms: u32 = 0,
};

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
const hold_limit_ms = 1000;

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

/// Starts the find bar's search for needle through the screen and the scrollback, and selects the newest match.
/// ASCII letters match either case. A needle that matches the same way as the last one keeps its results. An empty
/// needle ends the search.
pub fn find(self: *Session, needle: []const u8) void {
    self.lock();
    defer self.unlock();
    if (needle.len == 0) {
        vt.ghostty_search_free(self.search);
        self.search = null;
        return;
    }
    if (self.search == null and vt.ghostty_search_new(null, &self.search, self.terminal) != vt.GHOSTTY_SUCCESS) return;
    const value: vt.GhosttyString = .{ .ptr = needle.ptr, .len = needle.len };
    _ = vt.ghostty_search_set(self.search, vt.GHOSTTY_SEARCH_OPT_NEEDLE, &value);
    // The search sees the screen only once fed, and only then has a match to select.
    _ = vt.ghostty_search_feed(self.search);
    var index: usize = 0;
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) != vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_search_select_next(self.search);
}

/// Selects the next older match (the next newer one with back), wrapping around, and scrolls to it if it is out of view.
pub fn findNext(self: *Session, back: bool) void {
    self.lock();
    defer self.unlock();
    if (self.search == null) return;
    _ = if (back) vt.ghostty_search_select_prev(self.search) else vt.ghostty_search_select_next(self.search);
}

/// How many matches the search has found so far. selected is set to the selected one's place, counted from the
/// newest (1), or 0 if none is selected.
pub fn findCount(self: *Session, selected: *usize) usize {
    selected.* = 0;
    if (self.search == null) return 0;
    var total: usize = 0;
    var index: usize = 0;
    _ = vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_TOTAL_MATCHES, &total);
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_INDEX, &index) == vt.GHOSTTY_SUCCESS) selected.* = index + 1;
    return total;
}

/// Brings the search up to date with the terminal and writes its matches in view to out. The caller holds the lock.
fn matchesInView(self: *Session, out: []Match) usize {
    _ = vt.ghostty_search_feed(self.search);
    var current = std.mem.zeroes(vt.GhosttySelection);
    const has_current = vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_SELECTED_MATCH, &current) == vt.GHOSTTY_SUCCESS;

    // Asked once for the count, then for the matches.
    var found: vt.GhosttySelectionBuffer = .{ .ptr = null, .cap = 0, .len = 0 };
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &found) != vt.GHOSTTY_OUT_OF_SPACE) return 0;
    const all = alloc.alloc(vt.GhosttySelection, found.len) catch return 0;
    defer alloc.free(all);
    found = .{ .ptr = all.ptr, .cap = all.len, .len = 0 };
    if (vt.ghostty_search_get(self.search, vt.GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES, &found) != vt.GHOSTTY_SUCCESS) return 0;

    const cols = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS);
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    if (cols == 0 or rows == 0) return 0;
    var n: usize = 0;
    // The list can hold matches just outside the view, on the same page of the scrollback.
    for (all[0..found.len]) |match| {
        if (n == out.len) break;
        const start = self.inView(&match.start, rows);
        const end = self.inView(&match.end, rows);
        if (start == null and end == null) continue;
        out[n] = .{
            .start = start orelse .{ .x = 0, .y = 0 },
            .end = end orelse .{ .x = cols - 1, .y = rows - 1 },
            .selected = has_current and std.meta.eql(match.start, current.start) and std.meta.eql(match.end, current.end),
        };
        n += 1;
    }
    return n;
}

/// The cell in viewport coordinates, or null when it is out of view. The caller holds the lock.
fn inView(self: *Session, ref: *const vt.GhosttyGridRef, rows: u16) ?vt.GhosttyPointCoordinate {
    var point: vt.GhosttyPointCoordinate = undefined;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, ref, vt.GHOSTTY_POINT_TAG_VIEWPORT, &point) != vt.GHOSTTY_SUCCESS) return null;
    return if (point.y < rows) point else null;
}

/// Goes through the part of the scrollback that the last feed handed the search. It works on its own copy, so the lock
/// is not needed. Returns whether more of the scrollback is left for the next feed.
fn searchScrollback(self: *Session) bool {
    var status: vt.GhosttySearchStatus = vt.GHOSTTY_SEARCH_STATUS_RUNNING;
    while (status == vt.GHOSTTY_SEARCH_STATUS_RUNNING) {
        if (vt.ghostty_search_tick(self.search, &status) != vt.GHOSTTY_SUCCESS) return false;
    }
    return status == vt.GHOSTTY_SEARCH_STATUS_FEED_REQUIRED;
}

/// Whether the program asked for mouse events (vim with mouse=a, htop, ...). If so, clicks and the wheel go to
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

/// Sends a mouse event to the program in the format and mode it asked for. A wheel step is a press of button 4 or 5.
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
            .drag, .autoscroll => vt.GHOSTTY_MOUSE_ACTION_MOTION,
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
        var pressed = p.kind == .press or p.kind == .drag;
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

pub const PasteResult = enum(u8) { pasted = 0, rejected = 1, failed = 2 };

/// Pastes text into the shell, framed for the terminal's current mode (bracketed paste when the program asks for it).
/// Text that could run a command by itself (a line break outside bracketed paste, or the end-of-paste sequence) is
/// rejected unless allow_unsafe is set: ask the user, then call again with allow_unsafe.
pub fn paste(self: *Session, text: []const u8, allow_unsafe: bool) PasteResult {
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM, .value = .{ .delta = 0 } });
    self.lock();
    defer self.unlock();

    // A program that takes pastes as events gets one here in place of the text, and fetches the text afterwards.
    if (self.mode(vt.GHOSTTY_MODE_KITTY_PASTE_EVENTS)) {
        if (self.pasted) |old| alloc.free(old);
        self.pasted = alloc.dupe(u8, text) catch null;
    }
    self.sender = .user;
    defer self.sender = .terminal;
    var source = text;
    const mime: vt.GhosttyString = .{ .ptr = text_mime, .len = text_mime.len };
    const request: vt.GhosttyPaste = .{
        .size = @sizeOf(vt.GhosttyPaste),
        .location = vt.GHOSTTY_CLIPBOARD_LOCATION_STANDARD,
        .source = vt.GHOSTTY_PASTE_SOURCE_CLIPBOARD,
        .mimes = &mime,
        .mimes_len = 1,
        .reader = .{ .read = readPasteText, .userdata = @ptrCast(&source) },
        .allow_unsafe = allow_unsafe,
    };
    // The encoded bytes come back through onWritePty, which writes them to the PTY.
    return switch (vt.ghostty_terminal_paste(self.terminal, &request, null)) {
        vt.GHOSTTY_SUCCESS => .pasted,
        vt.GHOSTTY_REJECTED => .rejected,
        else => .failed,
    };
}

fn readPasteText(userdata: ?*anyopaque, _: vt.GhosttyString, writer: vt.GhosttyWriter) callconv(.c) bool {
    const text: *const []const u8 = @ptrCast(@alignCast(userdata orelse return false));
    const writeFn = writer.write orelse return false;
    return writeFn(writer.userdata, text.*.ptr, text.*.len);
}

/// The live screen (without the scrollback) as plain text, written to out. Returns the full length.
pub fn plainText(self: *Session, out: []u8) ?usize {
    self.lock();
    defer self.unlock();
    const screen = self.toScreenEnd(activePoint(0, 0)) orelse return null;
    return self.format(&screen, out, .plain);
}

/// The text printed since the last call, for the links panel: as VT sequences, so that hyperlinks (OSC 8) come with
/// it, with wrapped lines joined. The first call gives the scrollback and the screen; each later one gives what
/// scrolled up into the scrollback since the call before, and the screen again; nothing if nothing was printed. Of
/// more than history_rows rows, the last ones, so a pane printing a long log does not hold the lock for all of it
/// (#88). On the alternate screen (full-screen programs) it is that screen alone. Writes as much of the end of the
/// text as fits in out; returns how much it wrote.
pub fn newText(self: *Session, out: []u8) usize {
    if (!self.printed.load(.acquire)) return 0;
    self.lock();
    defer self.unlock();
    const total = self.get(usize, vt.GHOSTTY_TERMINAL_DATA_TOTAL_ROWS);
    const primary = self.get(vt.GhosttyTerminalScreen, vt.GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN) == vt.GHOSTTY_TERMINAL_SCREEN_PRIMARY;

    // From the mark, or the last history_rows rows if fewer. The mark has no value once its row is dropped from the
    // scrollback (or cleared).
    var first = std.math.lossyCast(u32, total -| history_rows);
    var mark: vt.GhosttyPointCoordinate = undefined;
    if (primary and self.link_mark != null and vt.ghostty_tracked_grid_ref_point(self.link_mark, vt.GHOSTTY_POINT_TAG_SCREEN, &mark) == vt.GHOSTTY_SUCCESS)
        first = @max(first, mark.y);
    const top: vt.GhosttyPoint = if (primary) .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = .{ .x = 0, .y = first } } } else activePoint(0, 0);
    const range = self.toScreenEnd(top) orelse return 0;
    // Under the lock, so what feed writes after this comes next time; if a step above failed, this time is tried again.
    self.printed.store(false, .release);
    const n = self.format(&range, out, .vt) orelse 0;

    if (primary) {
        if (self.link_mark == null) {
            _ = vt.ghostty_terminal_grid_ref_track(self.terminal, activePoint(0, 0), &self.link_mark);
        } else {
            _ = vt.ghostty_tracked_grid_ref_set(self.link_mark, self.terminal, activePoint(0, 0));
        }
    }
    return @min(n, out.len);
}

/// The rows that history and newText read at most, from the bottom; with the 10 MiB scrollback that create sets, the
/// start of a long scrollback is left out without formatting it.
const history_rows = 5000;

/// The screen and the scrollback above it (the alternate screen alone while a full-screen program shows it), as VT
/// sequences with their styles and hyperlinks and wrapped lines joined, for a closed tab opened again (Options.screen).
/// Of the last history_rows rows, as many whole lines from the end as fit in out. Returns how much it wrote.
pub fn history(self: *Session, out: []u8) usize {
    self.lock();
    defer self.unlock();
    const total = self.get(usize, vt.GHOSTTY_TERMINAL_DATA_TOTAL_ROWS);
    const first: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_SCREEN, .value = .{ .coordinate = .{ .x = 0, .y = std.math.lossyCast(u32, total -| history_rows) } } };
    const range = self.toScreenEnd(first) orelse return 0;
    const n = self.format(&range, out, .vt) orelse return 0;
    if (n <= out.len) return n;
    // Cut off at the start: the cut line goes, and each line after it starts with its own style.
    const line = std.mem.indexOf(u8, out, "\r\n") orelse return 0;
    const kept = out.len - line - 2;
    std.mem.copyForwards(u8, out[0..kept], out[line + 2 ..]);
    return kept;
}

/// The selected text, written to out. Returns the full length; 0 if nothing is selected.
pub fn selectionText(self: *Session, out: []u8) ?usize {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) != vt.GHOSTTY_SUCCESS) return 0;
    return self.format(&selection, out, .plain);
}

pub fn selectAll(self: *Session) void {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    if (vt.ghostty_terminal_select_all(self.terminal, &selection) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection);
}

/// Where a word ends when looking for a web address under the pointer: spaces, and marks that usually stand around an
/// address in text (quotes, angle brackets, a table's borders). Not those of the default word boundaries, such as
/// : / [ ] and the parentheses some addresses hold.
const link_boundaries = [_]u32{ ' ', '\t', '　', '"', '`', '<', '>', '|', '│' };
/// Also square brackets, for a word that holds a Markdown link such as [![image](address)](address), so that the word
/// is the address clicked.
const markdown_link_boundaries = link_boundaries ++ [_]u32{ '[', ']' };

/// What may be a web address under the pointer, for Cmd-click: the target of a hyperlink (OSC 8) there, or else the
/// word there, wrapped lines joined, for the caller to find an address in. Writes as much as fits in out; returns the
/// full length, 0 if there is nothing. A word that holds a Markdown link is cut to the part under the pointer only when
/// out holds it whole, so with a short out the length can be more than the next call writes.
pub fn linkAt(self: *Session, p: Pointer, out: []u8) usize {
    self.lock();
    defer self.unlock();

    var ref: vt.GhosttyGridRef = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = pointerCell(p) } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return 0;

    var n: usize = 0;
    switch (vt.ghostty_grid_ref_hyperlink_uri(&ref, out.ptr, out.len, &n)) {
        vt.GHOSTTY_SUCCESS, vt.GHOSTTY_OUT_OF_SPACE => if (n > 0) return n,
        else => {},
    }
    var selection: vt.GhosttySelection = undefined;
    return self.linkWord(ref, out, &selection);
}

/// Underlines address, the web address that the caller found in linkAt's text, where it is under the pointer (or the
/// whole hyperlink there), until the next call. A null pointer, or an address not there, takes the underline off. Returns whether what is
/// underlined changed.
pub fn underlineLink(self: *Session, p: ?Pointer, address: []const u8) bool {
    self.lock();
    defer self.unlock();
    const old = self.underlined_link;
    self.underlined_link = if (p) |pointer| self.linkSpan(pointer, address) else null;
    return !std.meta.eql(old, self.underlined_link);
}

/// Where address is under the pointer, in viewport cells: the cells in view of the hyperlink (OSC 8) there, or of the
/// address's part of the word there. The caller holds the lock.
fn linkSpan(self: *Session, p: Pointer, address: []const u8) ?Match {
    const cols = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS);
    const rows = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS);
    if (address.len == 0 or cols == 0 or rows == 0) return null;
    const cell = pointerCell(p);
    var ref: vt.GhosttyGridRef = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return null;

    // A hyperlink: all of it, whatever part of its target the caller took as the address.
    var uri_len: usize = 0;
    _ = vt.ghostty_grid_ref_hyperlink_uri(&ref, null, 0, &uri_len);
    if (uri_len > 0) {
        // The target, then room to read another cell's, one byte longer so a longer one does not fit and does not
        // count as the same.
        const both = alloc.alloc(u8, 2 * uri_len + 1) catch return null;
        defer alloc.free(both);
        const target = both[0..uri_len];
        if (vt.ghostty_grid_ref_hyperlink_uri(&ref, target.ptr, target.len, &uri_len) != vt.GHOSTTY_SUCCESS) return null;
        const at = @as(usize, cell.y) * cols + cell.x;
        var first = at;
        while (first > 0 and self.linksTo(first - 1, cols, target, both[uri_len..])) first -= 1;
        var last = at;
        while (last + 1 < @as(usize, cols) * rows and self.linksTo(last + 1, cols, target, both[uri_len..])) last += 1;
        return cellSpan(first, last, cols);
    }

    // The word whole, however long, as linkAt gives it to the caller: asked once for the length, then for the text.
    var selection: vt.GhosttySelection = undefined;
    var none: [0]u8 = .{};
    const text = alloc.alloc(u8, self.linkWord(ref, &none, &selection)) catch return null;
    defer alloc.free(text);
    const n = self.linkWord(ref, text, &selection);
    if (n > text.len) return null;
    const offset = std.mem.indexOf(u8, text[0..n], address) orelse return null;
    // Counted in cells of the whole screen, as the word can run on into the scrollback above the view or below it,
    // then cut to the view. Wrapped lines are joined in the text, so the cells run on from row to row.
    const here = self.onScreen(&ref) orelse return null;
    const start = self.onScreen(&selection.start) orelse return null;
    const end = self.onScreen(&selection.end) orelse return null;
    const top = (@as(usize, here.y) - cell.y) * cols;
    const first = @max(@as(usize, start.y) * cols + start.x + cellWidth(text[0..offset]), top);
    const last = @min((@as(usize, end.y) * cols + end.x) -| cellWidth(text[offset + address.len .. n]), top + @as(usize, cols) * rows - 1);
    return if (first <= last) cellSpan(first - top, last - top, cols) else null;
}

/// The cell on the whole screen, the scrollback included. The caller holds the lock.
fn onScreen(self: *Session, ref: *const vt.GhosttyGridRef) ?vt.GhosttyPointCoordinate {
    var point: vt.GhosttyPointCoordinate = undefined;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, ref, vt.GHOSTTY_POINT_TAG_SCREEN, &point) != vt.GHOSTTY_SUCCESS) return null;
    return point;
}

/// The hyperlink at viewport cell index (counted across the rows) links to target. buf is for reading it, one byte
/// longer than target. The caller holds the lock.
fn linksTo(self: *Session, index: usize, cols: u16, target: []const u8, buf: []u8) bool {
    var ref: vt.GhosttyGridRef = undefined;
    const coordinate: vt.GhosttyPointCoordinate = .{ .x = @intCast(index % cols), .y = @intCast(index / cols) };
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = coordinate } };
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return false;
    var n: usize = 0;
    if (vt.ghostty_grid_ref_hyperlink_uri(&ref, buf.ptr, buf.len, &n) != vt.GHOSTTY_SUCCESS) return false;
    return std.mem.eql(u8, buf[0..n], target);
}

/// Viewport cells first to last, counted across the rows.
fn cellSpan(first: usize, last: usize, cols: u16) Match {
    return .{
        .start = .{ .x = @intCast(first % cols), .y = @intCast(first / cols) },
        .end = .{ .x = @intCast(last % cols), .y = @intCast(last / cols) },
    };
}

/// How many cells text takes on screen.
fn cellWidth(text: []const u8) usize {
    var width: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (it.nextCodepoint()) |codepoint| width += vt.ghostty_unicode_codepoint_width(codepoint);
    return width;
}

/// The word at ref that may hold a web address, written as linkAt writes it, and where it is.
fn linkWord(self: *Session, ref: vt.GhosttyGridRef, out: []u8, selection: *vt.GhosttySelection) usize {
    const n = self.wordAt(ref, &link_boundaries, out, selection);
    if (std.mem.indexOf(u8, out[0..@min(n, out.len)], "](") == null) return n;
    return self.wordAt(ref, &markdown_link_boundaries, out, selection);
}

/// The word at ref, ending at the given marks (Ghostty's default ones for null), written as linkAt writes it, and where
/// it is.
fn wordAt(self: *Session, ref: vt.GhosttyGridRef, boundaries: ?[]const u32, out: []u8, selection: *vt.GhosttySelection) usize {
    var word = std.mem.zeroes(vt.GhosttyTerminalSelectWordOptions);
    word.size = @sizeOf(vt.GhosttyTerminalSelectWordOptions);
    word.ref = ref;
    if (boundaries) |marks| {
        word.boundary_codepoints = marks.ptr;
        word.boundary_codepoints_len = marks.len;
    }
    if (vt.ghostty_terminal_select_word(self.terminal, &word, selection) != vt.GHOSTTY_SUCCESS) return 0;
    return self.format(selection, out, .joined) orelse 0;
}

/// Whether any text is selected.
pub fn hasSelection(self: *Session) bool {
    self.lock();
    defer self.unlock();
    var selection: vt.GhosttySelection = undefined;
    return vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == vt.GHOSTTY_SUCCESS;
}

/// What Look Up shows for the pointer (a force click or a three-finger tap): the selected text when the pointer is on
/// it and it lies on one row in view, as the caller lays a one-line copy of it over the cells, or else the word there,
/// wrapped lines joined, as a double click selects it. Writes as much as fits in out and returns the full length, 0 for
/// nothing. start is set to the viewport cell where the text begins; the pointer's cell when a word begins above the
/// view.
pub fn lookUpAt(self: *Session, p: Pointer, out: []u8, start: *vt.GhosttyPointCoordinate) usize {
    self.lock();
    defer self.unlock();

    const cell = pointerCell(p);
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
    var ref: vt.GhosttyGridRef = undefined;
    if (vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) != vt.GHOSTTY_SUCCESS) return 0;
    var selection: vt.GhosttySelection = undefined;
    var on_selection = false;
    if (vt.ghostty_terminal_get(self.terminal, vt.GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == vt.GHOSTTY_SUCCESS)
        _ = vt.ghostty_terminal_selection_contains(self.terminal, &selection, point, &on_selection);
    // A selection dragged backward ends where it begins on screen.
    var ordered: vt.GhosttySelection = undefined;
    var first: vt.GhosttyPointCoordinate = undefined;
    var last: vt.GhosttyPointCoordinate = undefined;
    if (on_selection and
        vt.ghostty_terminal_selection_ordered(self.terminal, &selection, vt.GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) == vt.GHOSTTY_SUCCESS and
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.start, vt.GHOSTTY_POINT_TAG_VIEWPORT, &first) == vt.GHOSTTY_SUCCESS and
        vt.ghostty_terminal_point_from_grid_ref(self.terminal, &ordered.end, vt.GHOSTTY_POINT_TAG_VIEWPORT, &last) == vt.GHOSTTY_SUCCESS and
        first.y == last.y)
    {
        start.* = first;
        return self.format(&ordered, out, .plain) orelse 0;
    }

    const n = self.wordAt(ref, null, out, &selection);
    if (n == 0) return 0;
    start.* = cell;
    if (vt.ghostty_terminal_point_from_grid_ref(self.terminal, &selection.start, vt.GHOSTTY_POINT_TAG_VIEWPORT, &first) == vt.GHOSTTY_SUCCESS)
        start.* = first;
    return n;
}

/// Feeds a mouse event to the selection gesture and makes its result the terminal's selection.
/// Returns the autoscroll direction a drag asks for (GhosttySelectionGestureAutoscroll: 0 none, 1 up, 2 down).
/// The caller sends autoscroll events from a timer while it is not 0.
pub fn select(self: *Session, p: Pointer) u8 {
    self.lock();
    defer self.unlock();

    const kind: vt.GhosttySelectionGestureEventType = switch (p.kind) {
        .press => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_PRESS,
        .drag => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_DRAG,
        .release => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_RELEASE,
        .autoscroll => vt.GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_AUTOSCROLL_TICK,
    };
    var event: vt.GhosttySelectionGestureEvent = null;
    if (vt.ghostty_selection_gesture_event_new(null, &event, kind) != vt.GHOSTTY_SUCCESS) return 0;
    defer vt.ghostty_selection_gesture_event_free(event);

    var cell = pointerCell(p);
    var ref: vt.GhosttyGridRef = undefined;
    const point: vt.GhosttyPoint = .{ .tag = vt.GHOSTTY_POINT_TAG_VIEWPORT, .value = .{ .coordinate = cell } };
    const has_ref = vt.ghostty_terminal_grid_ref(self.terminal, point, &ref) == vt.GHOSTTY_SUCCESS;
    var position: vt.GhosttySurfacePosition = .{ .x = p.x, .y = p.y };
    var geometry: vt.GhosttySelectionGestureGeometry = .{ .columns = p.cols, .cell_width = p.cell_width, .padding_left = p.padding_left, .screen_height = p.screen_height };
    var time_ns = p.time_ns;
    var repeat_interval_ns = p.repeat_interval_ns;
    var repeat_distance = p.repeat_distance;
    var rectangle = p.rectangle;

    if (has_ref and p.kind != .autoscroll) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REF, &ref);
    if (p.kind != .release) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position);
    if (p.kind == .press) {
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_TIME_NS, &time_ns);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_INTERVAL_NS, &repeat_interval_ns);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_DISTANCE, &repeat_distance);
    }
    if (p.kind == .drag or p.kind == .autoscroll) {
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &geometry);
        _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_RECTANGLE, &rectangle);
    }
    if (p.kind == .autoscroll) _ = vt.ghostty_selection_gesture_event_set(event, vt.GHOSTTY_SELECTION_GESTURE_EVENT_OPT_VIEWPORT, &cell);

    var selection: vt.GhosttySelection = undefined;
    switch (vt.ghostty_selection_gesture_event(self.gesture, self.terminal, event, &selection)) {
        vt.GHOSTTY_SUCCESS => _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, &selection),
        // A plain click selects nothing and clears the old selection.
        vt.GHOSTTY_NO_VALUE => if (p.kind == .press) {
            _ = vt.ghostty_terminal_set(self.terminal, vt.GHOSTTY_TERMINAL_OPT_SELECTION, null);
        },
        else => {},
    }

    var autoscroll: vt.GhosttySelectionGestureAutoscroll = vt.GHOSTTY_SELECTION_GESTURE_AUTOSCROLL_NONE;
    _ = vt.ghostty_selection_gesture_get(self.gesture, self.terminal, vt.GHOSTTY_SELECTION_GESTURE_DATA_AUTOSCROLL, &autoscroll);
    return @intCast(autoscroll);
}

/// The cell under the pointer, clamped to the grid.
fn pointerCell(p: Pointer) vt.GhosttyPointCoordinate {
    return .{ .x = @intCast(cellIndex(p.x, p.padding_left, p.cell_width, p.cols)), .y = cellIndex(p.y, p.padding_top, p.cell_height, p.rows) };
}

fn cellIndex(px: f64, padding: u32, cell: u32, count: u32) u32 {
    const offset = px - @as(f64, @floatFromInt(padding));
    if (offset <= 0 or cell == 0 or count == 0) return 0;
    return @min(@as(u32, @intFromFloat(offset / @as(f64, @floatFromInt(cell)))), count - 1);
}

/// Writes the text inside selection to out, and returns its full length. The caller holds the lock.
/// plain: each row its own line, and what does not fit in out cut off at the end.
/// joined: as plain, but wrapped lines joined.
/// vt: with its styles and hyperlinks, wrapped lines joined, each line ending in \r\n, and what does not fit cut off at the start.
fn format(self: *Session, selection: *const vt.GhosttySelection, out: []u8, comptime as: enum { plain, joined, vt }) ?usize {
    var formatter: vt.GhosttyFormatter = null;
    if (vt.ghostty_formatter_terminal_new(null, &formatter, self.terminal) != vt.GHOSTTY_SUCCESS) return null;
    defer vt.ghostty_formatter_free(formatter);
    _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_SELECTION, selection);
    if (as != .plain) {
        var unwrap = true;
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap);
    }
    if (as == .vt) {
        var emit: vt.GhosttyFormatterFormat = vt.GHOSTTY_FORMATTER_FORMAT_VT;
        // Not the palette, which the default adds: written into another terminal (history), it would hold that
        // terminal's colors and leave them out of a switch between light and dark mode.
        var extras: vt.GhosttyFormatterExtras = vt.GHOSTTY_FORMATTER_EXTRA_STYLE | vt.GHOSTTY_FORMATTER_EXTRA_HYPERLINK;
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_EMIT, &emit);
        _ = vt.ghostty_formatter_set(formatter, vt.GHOSTTY_FORMATTER_OPT_EXTRAS, &extras);
    }

    var buf: [*c]u8 = null;
    var n: usize = 0;
    if (vt.ghostty_formatter_format_alloc(formatter, null, &buf, &n) != vt.GHOSTTY_SUCCESS) return null;
    defer vt.ghostty_free(null, buf, n);

    const m = @min(n, out.len);
    const from = if (as == .vt) n - m else 0;
    if (m > 0) @memcpy(out[0..m], buf[from..][0..m]);
    return n;
}

/// From top to the last cell of the active screen (the screen without the scrollback), for format. The caller holds
/// the lock. null on failure.
fn toScreenEnd(self: *Session, top: vt.GhosttyPoint) ?vt.GhosttySelection {
    const end = activePoint(self.get(u16, vt.GHOSTTY_TERMINAL_DATA_COLS) - 1, self.get(u16, vt.GHOSTTY_TERMINAL_DATA_ROWS) - 1);
    var range = std.mem.zeroes(vt.GhosttySelection);
    if (vt.ghostty_terminal_grid_ref(self.terminal, top, &range.start) != vt.GHOSTTY_SUCCESS) return null;
    if (vt.ghostty_terminal_grid_ref(self.terminal, end, &range.end) != vt.GHOSTTY_SUCCESS) return null;
    return range;
}

fn activePoint(x: u16, y: u16) vt.GhosttyPoint {
    return .{ .tag = vt.GHOSTTY_POINT_TAG_ACTIVE, .value = .{ .coordinate = .{ .x = x, .y = y } } };
}

fn lock(self: *Session) void {
    _ = std.c.pthread_mutex_lock(&self.mutex);
}

fn unlock(self: *Session) void {
    _ = std.c.pthread_mutex_unlock(&self.mutex);
}

/// Writes directly to the terminal and signals that the screen changed.
fn feed(self: *Session, bytes: []const u8) void {
    self.lock();
    vt.ghostty_terminal_vt_write(self.terminal, bytes.ptr, bytes.len);
    self.unlock();
    self.changed();
}

/// Signals that the screen changed.
fn changed(self: *Session) void {
    self.printed.store(true, .release);

    if (!self.dirty.swap(true, .acq_rel)) {
        if (self.callbacks.on_wakeup) |f| f(self.callbacks.userdata);
    }
}

fn readLoop(self: *Session) void {
    var buf: [64 * 1024]u8 = undefined;
    var fds = [_]c.struct_pollfd{
        .{ .fd = self.pty.master, .events = c.POLLIN, .revents = 0 },
        .{ .fd = self.wake_pipe[0], .events = c.POLLIN, .revents = 0 },
    };
    while (true) {
        fds[0].events = if (self.outbox.waiting() > 0) c.POLLIN | c.POLLOUT else c.POLLIN;
        if (c.poll(&fds, fds.len, -1) < 0) {
            if (std.c._errno().* == c.EINTR) continue;
            break;
        }
        if (fds[1].revents != 0) {
            const woken = c.read(self.wake_pipe[0], &buf, buf.len);
            if (woken <= 0 or std.mem.indexOfScalar(u8, buf[0..@intCast(woken)], wake_stop) != null) return;
        }
        if (fds[0].revents & c.POLLOUT != 0) self.outbox.flush(self.pty);
        if (fds[0].revents & ~@as(c_short, c.POLLOUT) == 0) continue;

        const n = c.read(self.pty.master, &buf, buf.len);
        if (n < 0 and (std.c._errno().* == c.EINTR or std.c._errno().* == c.EAGAIN)) continue;
        // When the child exits, read returns 0 or EIO.
        if (n <= 0) break;

        _ = self.received.fetchAdd(@intCast(n), .monotonic);
        self.feed(buf[0..@intCast(n)]);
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

fn onTitleChanged(_: vt.GhosttyTerminal, userdata: ?*anyopaque) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (self.callbacks.on_title) |f| f(self.callbacks.userdata);
}

fn onBell(_: vt.GhosttyTerminal, userdata: ?*anyopaque) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (self.callbacks.on_bell) |f| f(self.callbacks.userdata);
}

/// A program asks for a notification (OSC 9, as Claude Code sends when it needs the user, or OSC 777 with a title, #314).
fn onNotification(_: vt.GhosttyTerminal, userdata: ?*anyopaque, notification: [*c]const vt.GhosttyTerminalDesktopNotification) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    const notify = self.callbacks.on_notify orelse return;
    const sent = notification.*;
    notify(self.callbacks.userdata, sent.title.ptr, sent.title.len, sent.body.ptr, sent.body.len);
}

/// A program reports how far along it is (OSC 9;4, #314). The library keeps a report until the program removes it or
/// the terminal is reset, also past the program's end; the app takes it off at the shell's prompt.
fn onProgress(_: vt.GhosttyTerminal, userdata: ?*anyopaque, report: [*c]const vt.GhosttyTerminalProgressReport) callconv(.c) void {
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
fn onProgramStatus(_: vt.GhosttyTerminal, userdata: ?*anyopaque, report: [*c]const vt.GhosttyTerminalProgramStatus) callconv(.c) void {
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
fn onSemanticPrompt(_: vt.GhosttyTerminal, userdata: ?*anyopaque, event: [*c]const vt.GhosttyTerminalSemanticPrompt) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (event.*.kind != vt.GHOSTTY_SEMANTIC_PROMPT_PROMPT_START or event.*.prompt_kind != vt.GHOSTTY_SEMANTIC_PROMPT_PROMPT_PRIMARY or !self.reported) return;
    self.reported = false;
    if (self.callbacks.on_status) |tell| tell(self.callbacks.userdata, .clear, .unsaid, null, 0, null, 0);
}

/// The program asks that the screen stays as it is (held) until it has drawn the next one, or lets it go: by itself,
/// with a full reset, or because the terminal was resized (holdLeft). Called from inside libghostty-vt, so the mutex
/// is already held.
fn onRenderHold(_: vt.GhosttyTerminal, userdata: ?*anyopaque, held: bool) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    self.hold_started_ms = if (held) clock.nowMs() else null;
}

/// The kind of data upaa pastes and takes as a copy: plain text.
const text_mime = "text/plain";

/// A program copies by itself (OSC 52, as tmux, Neovim and Claude Code do on the far side of ssh, where they cannot
/// reach the Mac's clipboard; also iTerm2's OSC 1337 Copy and Kitty's OSC 5522): gives the text to on_copy, without
/// asking, as Ghostty does by default (clipboard-write = allow), and refuses what copiedText leaves out (#304). A copy
/// for the selection or the primary clipboard, which macOS does not have (Neovim's "*y), arrives too (#318).
/// Called from inside ghostty_terminal_vt_write, so the mutex is already held.
fn onClipboardWrite(_: vt.GhosttyTerminal, userdata: ?*anyopaque, request: [*c]const vt.GhosttyClipboardWrite) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    var reply = std.mem.zeroes(vt.GhosttyClipboardWriteReply);
    reply.size = @sizeOf(vt.GhosttyClipboardWriteReply);
    reply.result = vt.GHOSTTY_CLIPBOARD_WRITE_RESULT_UNSUPPORTED;
    if (self.callbacks.on_copy) |copy| if (copiedText(request)) |text| {
        copy(self.callbacks.userdata, text.ptr, text.len);
        reply.result = vt.GHOSTTY_CLIPBOARD_WRITE_RESULT_SUCCESS;
    };
    if (request.*.reply) |answer| answer(request, &reply);
}

/// The plain text of a copy. null for other kinds of data, for no text, and for an order to clear the clipboard.
fn copiedText(request: [*c]const vt.GhosttyClipboardWrite) ?[]const u8 {
    var i: usize = 0;
    while (i < request.*.contents_len) : (i += 1) {
        const content = request.*.contents[i];
        if (content.data.len == 0 or content.mime.len < text_mime.len) continue;
        if (std.mem.startsWith(u8, content.mime.ptr[0..content.mime.len], text_mime)) return content.data.ptr[0..content.data.len];
    }
    return null;
}

/// The library's answer to a refused clipboard read, as onWritePty kept it.
const Refusal = struct {
    bytes: [refusal_max]u8 = undefined,
    len: usize = 0,
};
/// Room for the refusals the library writes: an empty OSC 52 answer, or a status of the Kitty protocol (OSC 5522).
const refusal_max = 64;
/// How the answer to an OSC 52 read begins, the one kind of read the user is asked about.
const osc52_answer = "\x1b]52;";
/// How much text answerClipboardRead encodes at a time; a multiple of 3, so that only the last piece is padded.
const base64_piece = 3 * 1024;

/// A program asks what the clipboard holds (OSC 52 with "?", as Neovim's "+p and "*p do on the far side of ssh, #318).
/// The library wants its answer before this returns, and the user's takes longer, so it is told that the read is
/// refused, its answer (an empty clipboard) is kept back from the program (refusal), and on_clipboard_read has the
/// user asked; answerClipboardRead sends the kept answer, with the text when the user allows it. One read waits at a
/// time: the next one, until that answer, gets the empty clipboard at once, and so does every read when nobody
/// listens. A read of the Kitty protocol (OSC 5522) is refused without asking, but for the one that follows a paste
/// (granted): that program was given a paste event in place of the text, and gets the text paste() kept.
/// Called from inside ghostty_terminal_vt_write, so the mutex is already held.
fn onClipboardRead(_: vt.GhosttyTerminal, userdata: ?*anyopaque, request: [*c]const vt.GhosttyClipboardRead) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    const answer = request.*.reply orelse return;
    var reply = std.mem.zeroes(vt.GhosttyClipboardReadReply);
    reply.size = @sizeOf(vt.GhosttyClipboardReadReply);
    reply.result = vt.GHOSTTY_CLIPBOARD_READ_RESULT_DENIED;
    if (request.*.granted) {
        const text = self.pasted orelse return answer(request, &reply);
        // The fetch a paste allows is the only one, so the text need not stay.
        defer {
            alloc.free(text);
            self.pasted = null;
        }
        const content: vt.GhosttyClipboardContent = .{
            .mime = .{ .ptr = text_mime, .len = text_mime.len },
            .data = .{ .ptr = text.ptr, .len = text.len },
        };
        reply.result = vt.GHOSTTY_CLIPBOARD_READ_RESULT_SUCCESS;
        reply.contents = &content;
        reply.contents_len = 1;
        self.sender = .user;
        defer self.sender = .terminal;
        return answer(request, &reply);
    }
    var refusal: Refusal = .{};
    self.refusal = &refusal;
    answer(request, &reply);
    self.refusal = null;
    const held = refusal.bytes[0..refusal.len];
    if (self.callbacks.on_clipboard_read) |ask| if (self.unanswered_read == null and std.mem.startsWith(u8, held, osc52_answer)) {
        self.unanswered_read = refusal;
        return ask(self.callbacks.userdata);
    };
    self.send(.terminal, held);
}

/// Answers the clipboard read on_clipboard_read asked about: with text when the user lets the program read it, with
/// the empty clipboard when not (null). The text goes where the kept answer has none, after its last ";"
/// (OSC 52 ; clipboard ; text in base64).
pub fn answerClipboardRead(self: *Session, text: ?[]const u8) void {
    self.lock();
    defer self.unlock();
    const refusal = self.unanswered_read orelse return;
    self.unanswered_read = null;
    const empty = refusal.bytes[0..refusal.len];
    const end = (std.mem.lastIndexOfScalar(u8, empty, ';') orelse return) + 1;
    self.send(.user, empty[0..end]);
    const encoder = std.base64.standard.Encoder;
    var encoded: [encoder.calcSize(base64_piece)]u8 = undefined;
    var rest = text orelse "";
    while (rest.len > 0) {
        const piece = rest[0..@min(rest.len, base64_piece)];
        self.send(.user, encoder.encode(&encoded, piece));
        rest = rest[piece.len..];
    }
    self.send(.user, empty[end..]);
}

/// Answers what kind of terminal this is (CSI c and its variants) as the library does by default, a VT220 with color,
/// and adds clipboard access as Ghostty does, so that a program that asks first (Vim's osc52 package, Neovim from 0.12)
/// knows its copies arrive (onClipboardWrite). Neovim 0.10 and 0.11 ask for the Ms capability instead (XTGETTCAP),
/// which libghostty-vt answers by itself (#306).
fn onDeviceAttributes(_: vt.GhosttyTerminal, _: ?*anyopaque, out: [*c]vt.GhosttyDeviceAttributes) callconv(.c) bool {
    const features = [_]u16{ vt.GHOSTTY_DA_FEATURE_ANSI_COLOR, vt.GHOSTTY_DA_FEATURE_CLIPBOARD };
    out.*.primary.conformance_level = vt.GHOSTTY_DA_CONFORMANCE_VT220;
    @memcpy(out.*.primary.features[0..features.len], &features);
    out.*.primary.num_features = features.len;
    out.*.secondary.device_type = vt.GHOSTTY_DA_DEVICE_TYPE_VT220;
    return true;
}

/// The name and version a program learns when it asks which terminal this is (XTVERSION, CSI > q).
const xtversion: []const u8 = "upaa " ++ version.current;

/// Answers XTVERSION as upaa, in place of the library's "libghostty", so that a program can tell upaa apart (#317).
fn onXtversion(_: vt.GhosttyTerminal, _: ?*anyopaque) callconv(.c) vt.GhosttyString {
    return .{ .ptr = xtversion.ptr, .len = xtversion.len };
}

/// Answers a program that asks whether the colors are light or dark (CSI ? 996 n) with the mode setColors last gave,
/// and not at all before it. Called from inside ghostty_terminal_vt_write, so the mutex is already held.
fn onColorScheme(_: vt.GhosttyTerminal, userdata: ?*anyopaque, out: [*c]vt.GhosttyColorScheme) callconv(.c) bool {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return false));
    const scheme: vt.GhosttyColorScheme = if (self.dark orelse return false) vt.GHOSTTY_COLOR_SCHEME_DARK else vt.GHOSTTY_COLOR_SCHEME_LIGHT;
    out.* = scheme;
    return true;
}

/// Answers a program that asks how big the terminal is (XTWINOPS, CSI 14, 16, 18 and 19 t), and gives the in-band
/// size reports of a program that asked for them (mode 2048), from the size resize last gave; image viewers ask for
/// the cell's size in pixels (#375). Called from inside ghostty_terminal_vt_write or ghostty_terminal_resize, so the
/// mutex is already held.
fn onSize(_: vt.GhosttyTerminal, userdata: ?*anyopaque, out: [*c]vt.GhosttySizeReportSize) callconv(.c) bool {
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

/// The most processes of the shell's jobs that upaa follows. A shell with more counts as one that does not report.
const max_job_pids = 32;
const jobs_prefix = "7385;jobs=";
/// The most digits of a process ID on macOS (its PID_MAX is 99999).
const pid_digits = 5;
/// The longest sequence the terminal keeps (OSC 7385;jobs=pid,pid,...), room for max_job_pids process IDs and their
/// commas. A longer one comes cut, and counts as no report.
const jobs_sequence_max = jobs_prefix.len + max_job_pids * (pid_digits + 1);

/// Takes the process IDs of the jobs from upaa's zsh and fish startup files (OSC 7385;jobs=pid,pid,...) and ignores
/// any other sequence. Called from inside ghostty_terminal_vt_write, so the mutex is already held.
fn onUnknownSequence(_: vt.GhosttyTerminal, userdata: ?*anyopaque, sequence: [*c]const vt.GhosttyTerminalUnknownSequence) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (sequence.*.tag != vt.GHOSTTY_TERMINAL_UNKNOWN_SEQUENCE_OSC) return;
    const osc = sequence.*.value.osc;
    if (osc.content.len < jobs_prefix.len) return;
    const content = osc.content.ptr[0..osc.content.len];
    if (!std.mem.startsWith(u8, content, jobs_prefix)) return;
    self.job_count = if (osc.truncated) -1 else parseJobs(content[jobs_prefix.len..], &self.job_pids);
}

/// Writes the process IDs in a list separated by commas into pids, leaving out 0, which fish gives a job's functions
/// and builtins. Returns how many, or -1 for "-1", which the startup files send while a command runs, and for a list
/// that does not parse or fit.
fn parseJobs(list: []const u8, pids: []c.pid_t) i32 {
    if (std.mem.eql(u8, list, "-1")) return -1;
    var n: usize = 0;
    var fields = std.mem.tokenizeScalar(u8, list, ',');
    while (fields.next()) |field| {
        const pid = std.fmt.parseInt(c.pid_t, field, 10) catch return -1;
        if (pid <= 0) continue;
        if (n == pids.len) return -1;
        pids[n] = pid;
        n += 1;
    }
    return @intCast(n);
}

fn waitForText(self: *Session, needle: []const u8, out: []u8) !void {
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        const n = self.plainText(out) orelse return error.FormatFailed;
        if (std.mem.indexOf(u8, out[0..@min(n, out.len)], needle) != null) return;
        _ = c.usleep(10 * 1000);
    }
    return error.Timeout;
}

test "shell output reaches the terminal" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();

    // Wait for the shell to compute the result so it can be told apart from input echo.
    self.write("echo upaa-$((40+2))\n");
    var out: [4096]u8 = undefined;
    try self.waitForText("upaa-42", &out);
    try std.testing.expect(self.takeDirty());
}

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
    try self.waitForText("bell-sent", &out);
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
    try self.waitForText("copy-sent", &out);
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
    try self.waitForText("ready", &out);

    // The clipboard is asked for (as Neovim's "+p does), then the primary one before the user has answered: only
    // the second read is answered, with nothing.
    self.feed("\x1b]52;c;?\x07\x1b]52;p;?\x07");
    try self.waitForText("]52;p;", &out);
    try std.testing.expectEqual(@as(usize, 1), asked.times);
    try std.testing.expect(std.mem.indexOf(u8, out[0..self.plainText(&out).?], "]52;c;") == null);

    // The user lets it read "hello".
    self.answerClipboardRead("hello");
    try self.waitForText("]52;c;aGVsbG8=", &out);

    // The next read asks again; refused, it gets nothing.
    self.feed("\x1b]52;s;?\x07");
    try std.testing.expectEqual(@as(usize, 2), asked.times);
    self.answerClipboardRead(null);
    try self.waitForText("]52;s;", &out);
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
    try self.waitForText("ready", &out);
    var fetch = std.mem.zeroes(vt.GhosttyClipboardRead);
    fetch.granted = true;
    fetch.reply = &Fetched.reply;

    // Nothing was pasted as an event: nothing to fetch.
    try std.testing.expectEqual(PasteResult.pasted, self.paste("typed", false));
    try self.waitForText("typed", &out);
    self.lock();
    onClipboardRead(self.terminal, self, &fetch);
    self.unlock();
    try std.testing.expectEqual(@as(?usize, null), Fetched.len);

    // The program turns paste events on (mode 5522): a paste sends the event, not the text, which waits for the fetch.
    self.feed("\x1b[?5522h");
    try std.testing.expectEqual(PasteResult.pasted, self.paste("fetched", false));
    try self.waitForText("]5522;", &out);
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
    try self.waitForText("notes-sent", &out);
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
    try self.waitForText("status-sent", &out);
    try std.testing.expectEqualStrings("working unsaid claude-code \nblocked permission claude-code Apply?\nclear unsaid  \ndone unsaid  \nclear unsaid  \n", heard.text[0..heard.len]);
}

test "a program that asks whether the terminal takes status reports gets an answer (#350)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033]7501;?\\007'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The answer comes as input, which the terminal echoes with the escape as ^[.
    try self.waitForText("]7501;?", &out);
}

test "a program that asks what the terminal is learns that it takes copies (#304)" {
    // Device attributes (CSI c), then the Ms capability (XTGETTCAP, "Ms" in hex), which Neovim 0.10 and 0.11 ask for.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[c\\033P+q4D73\\033\\\\'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[. Ms is OSC 52, in upper-case hex
    // ("\\E]52;%p1%s;%p2%s\\007"), which Neovim reads as its start, an escape and "]52".
    try self.waitForText("[?62;22;52c", &out);
    try self.waitForText("P1+r4D73=" ++ std.fmt.bytesToHex("\\E]52;%p1%s;%p2%s\\007", .upper), &out);
}

test "a program that asks learns that the terminal is upaa, and whether its colors are light or dark (#317)" {
    // The colors (CSI ? 996 n) and the terminal (XTVERSION, CSI > q), and the colors again after a line of input.
    // read -r, as the answer to XTVERSION ends in a backslash, which would join the next line to this one.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?996n\\033[>q'; read -r _; printf '\\033[?996n'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[.
    try self.waitForText("P>|" ++ xtversion, &out);
    // The first question, from before the colors were set, got no answer by now, as the answers come in order. A
    // switch says nothing to a program that did not ask to hear of one, so the one report is the second answer.
    self.setColors(&Config{}, true);
    self.setColors(&Config{}, false);
    self.write("\n");
    try self.waitForText("[?997;2n", &out);
    const n = @min(self.plainText(&out).?, out.len);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, out[0..n], "[?997;"));
}

test "a program that asked to hear of it learns of each switch between light and dark mode (#317)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?2031hasked'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("asked", &out);
    self.setColors(&Config{}, true);
    try self.waitForText("[?997;1n", &out);
    // The same mode again, as when the config file is saved, is no switch.
    self.setColors(&Config{}, true);
    self.setColors(&Config{}, false);
    try self.waitForText("[?997;2n", &out);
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
    try self.waitForText("[8;30;100t", &out);
    try self.waitForText("[6;16;8t", &out);
    try self.waitForText("[4;480;800t", &out);
    try self.waitForText("[48;30;100;480;800t", &out);
    self.resize(.{ .cols = 90, .rows = 20 }, 8, 16);
    try self.waitForText("[48;20;90;320;720t", &out);
}

test "a program that asks whether the terminal shows Kitty images gets no answer, on either screen (#351)" {
    // A Kitty graphics query on the main screen and on the alternate screen, then device attributes (CSI c).
    const query = "\\033_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\\033\\\\";
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '" ++ query ++ "\\033[?1049h" ++ query ++ "\\033[c'; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    // The replies come as input, which the terminal echoes with the escape as ^[. They come in order, so by the answer
    // to the last question an answer to either Kitty query would have come.
    try self.waitForText("[?62;22;52c", &out);
    const n = @min(self.plainText(&out).?, out.len);
    try std.testing.expect(std.mem.indexOf(u8, out[0..n], "_Gi=") == null);
}

test "a title set by the program can be read back" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033]2;upaa-title\\007title-sent'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("title-sent", &out);
    var buf: [64]u8 = undefined;
    const n = self.title(&buf);
    try std.testing.expectEqualStrings("upaa-title", buf[0..n]);
}

test "the shell starts in the given directory, and its current directory can be read back" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "pwd; cd /bin && echo moved; read _", .cwd = "/usr" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("moved", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "/usr") != null);
    var buf: [1024]u8 = undefined;
    try std.testing.expectEqualStrings("/bin", buf[0..self.cwd(&buf)]);
}

test "the child gets its terminal and none of this process's other files (#387)" {
    // Well above the numbers the shell gives its own files.
    const extra = 100;
    try std.testing.expectEqual(extra, c.dup2(c.STDERR_FILENO, extra));
    defer _ = c.close(extra);
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = std.fmt.comptimePrint("test -t 0 && test -t 1 && test -t 2 && echo terminal; test -e /dev/fd/{d} || echo closed; echo checked; read _", .{extra}),
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("checked", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "terminal\nclosed\nchecked") != null);
}

test "resize is visible to the child" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();

    self.resize(.{ .cols = 100, .rows = 30 }, 8, 16);
    self.write("stty size\n");
    var out: [4096]u8 = undefined;
    try self.waitForText("30 100", &out);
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
    try self.waitForPrompt(80, &out);

    // From the second prompt on, the marks come from PS1, which is how they are drawn again on each redraw. The first
    // prompt stays above, as an earlier prompt does, and is rewrapped like any other line. (A clear would leave it in
    // the scrollback, where a resize can bring it back.) The output is computed, so the typed command is not taken for
    // it, in a way both shells read alike.
    self.write("printf 'done-%s\\n' 42\n");
    try self.waitForText("done-42", &out);
    var tries: usize = 0;
    while (try self.countPrompts(&out) < 2) : (tries += 1) {
        if (tries == 500) return error.Timeout;
        _ = c.usleep(10 * 1000);
    }

    // The last width is not 80, where the first prompt alone would match waitForPrompt.
    for ([_]u16{ 50, 70, 40, 60 }) |cols| {
        self.resize(.{ .cols = cols, .rows = 24 }, 8, 16);
        try self.waitForPrompt(cols, &out);
    }
    _ = c.usleep(200 * 1000);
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
    try self.waitForText(line[0 .. dashes + 9], out);
}

test "closing does not wait for a child that ignores the hangup (#164)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "trap '' HUP; echo ready; while :; do sleep 1; done" });
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);
    // The test ends before the child's grace, so it ends the child itself.
    const child = self.pty.child;
    defer _ = c.kill(child, c.SIGKILL);
    var start: std.c.timespec = undefined;
    var end: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.MONOTONIC, &start);
    self.destroy();
    _ = std.c.clock_gettime(.MONOTONIC, &end);
    // Far below the child's grace, with room for a loaded machine.
    try std.testing.expect(end.sec - start.sec < 2);
}

test "a program the shell runs in the foreground is told from the shell" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    self.write("sleep 5\n");
    var name: [64]u8 = undefined;
    var n: isize = -1;
    var tries: usize = 0;
    while (tries < 50) : (tries += 1) {
        n = self.running(&name);
        if (n > 0 and std.mem.eql(u8, name[0..@intCast(n)], "sleep")) break;
        _ = c.usleep(100 * 1000);
    }
    try std.testing.expectEqualStrings("sleep", name[0..@intCast(@max(n, 0))]);
}

test "a job the shell runs in the background is counted among its programs" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    self.write("sleep 5 &\n");
    try self.waitForPrograms("sleep\n");
}

test "zsh with upaa's startup files reports its jobs, but not the ones it disowned" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try self.waitForPrompt(80, &out);
    try self.waitForPrograms("");
    // Themes start their daemons this way, as powerlevel10k does gitstatusd. It stays on the terminal, but is no job.
    self.write("sleep 3 &!; echo disowned-$((1+1))\n");
    try self.waitForText("disowned-2", &out);
    self.write("sleep 30 &\n");
    try self.waitForPrograms("\n");
    self.write("kill %1; wait\n");
    try self.waitForPrograms("");
    // A job that ends at the prompt is no longer counted, though no new prompt reports it (#129).
    self.write("sleep 1 &\n");
    try self.waitForPrograms("\n");
    try self.waitForPrograms("");
    // A shell that replaces zsh keeps its pid and does not report, so the terminal's processes stand for its jobs (#94).
    self.write("sleep 30 &\n");
    try self.waitForPrograms("\n");
    self.write("exec /bin/sh\n");
    try self.waitForPrograms("sleep\n");
}

test "fish with upaa's startup file reports its jobs, but not the ones it disowned" {
    try skipUnless("command -v fish >/dev/null");
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try self.waitForPrompt(80, &out);
    try self.waitForPrograms("");
    self.write("sleep 3 & disown; echo disowned-(math 1+1)\n");
    try self.waitForText("disowned-2", &out);
    self.write("sleep 30 &\n");
    try self.waitForPrograms("\n");
    self.write("kill (jobs -p); wait\n");
    try self.waitForPrograms("");
    // A job that ends at the prompt is no longer counted, though no new prompt reports it (#129).
    self.write("sleep 1 &\n");
    try self.waitForPrograms("\n");
    try self.waitForPrograms("");
    // fish will not exec while it has jobs, so this one is disowned, and found on the terminal after the exec.
    self.write("sleep 30 & disown\n");
    try self.waitForPrograms("");
    self.write("exec /bin/sh\n");
    try self.waitForPrograms("sleep\n");
}

test "claude typed in zsh or fish with upaa's startup files gets upaa's Claude Code plugin (#255)" {
    // A stand-in for claude, first on the PATH, that prints its first argument and the name of its second.
    const claude = "d=$(mktemp -d) && printf '#!/bin/sh\\necho \"got $1 ${2##*/}\"\\n' > \"$d/claude\" && " ++
        "chmod +x \"$d/claude\" && PATH=\"$d:$PATH\" UPAA_CLAUDE_PLUGIN=\"$PWD/Resources/claude-plugin\" ";
    try expectClaudeGetsPlugin(claude ++
        "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i");
    try skipUnless("command -v fish >/dev/null");
    try expectClaudeGetsPlugin(claude ++
        "XDG_CONFIG_HOME=\"$PWD/tests\" XDG_DATA_DIRS=\"$PWD/Resources/shell-integration\" exec fish -i");
}

fn expectClaudeGetsPlugin(command: [*:0]const u8) !void {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = command });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try self.waitForPrompt(80, &out);
    self.write("claude\n");
    try self.waitForText("got --plugin-dir claude-plugin", &out);
}

/// Waits until programs gives the names expected.
fn waitForPrograms(self: *Session, expected: []const u8) !void {
    var names: [256]u8 = undefined;
    var n: usize = 0;
    var tries: usize = 0;
    while (tries < 500) : (tries += 1) {
        n = self.programs(&names);
        if (std.mem.eql(u8, names[0..n], expected)) return;
        _ = c.usleep(10 * 1000);
    }
    try std.testing.expectEqualStrings(expected, names[0..n]);
}

test "the jobs reported by the shell stand for them while their processes run" {
    // The last one, launchd, is no child of the shell, as a process that takes the pid of a job that ended is not.
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "sleep 5 & a=$!; sleep 0 & printf '\\033]7385;jobs=%s,%s,1\\007' $a $!; read _",
    });
    defer self.destroy();
    try self.waitForPrograms("\n");
}

test "the jobs the shell reports are read, and a list that does not parse or fit counts as no report" {
    var pids: [2]c.pid_t = undefined;
    try std.testing.expectEqual(@as(i32, 0), parseJobs("", &pids));
    try std.testing.expectEqual(@as(i32, -1), parseJobs("-1", &pids));
    try std.testing.expectEqual(@as(i32, 2), parseJobs("12,0,34", &pids));
    try std.testing.expectEqualSlices(c.pid_t, &.{ 12, 34 }, &pids);
    try std.testing.expectEqual(@as(i32, -1), parseJobs("12,34,56", &pids));
    try std.testing.expectEqual(@as(i32, -1), parseJobs("12,x", &pids));
}

fn typeText(self: *Session, text: []const u8) void {
    for (text) |ch| self.key(.{ .key_code = 0xFFFF, .action = .press, .text = @ptrCast(&ch), .text_len = 1 });
}

test "keys are encoded for the child" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "/bin/sh" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    // Ctrl+C (keycode 8 is C) stops sleep, and the next command runs.
    self.typeText("sleep 100");
    self.key(.{ .key_code = 36, .action = .press });
    _ = c.usleep(200 * 1000);
    self.key(.{ .key_code = 8, .action = .press, .mods = KeyEvent.Mods.ctrl, .unshifted_codepoint = 'c' });
    self.typeText("echo key-$((1+1))");
    self.key(.{ .key_code = 36, .action = .press });
    try self.waitForText("key-2", &out);
}

test "Option types as Alt only in a press that says so" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "stty raw -echo; echo ready; head -c 5 | od -An -tx1 | tr -s ' '; read _",
    });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);

    // Option-B (keycode 11 is B): ESC b as Alt, and ∫ (e2 88 ab) as the character Option types.
    self.key(.{ .key_code = 11, .action = .press, .mods = KeyEvent.Mods.alt, .unshifted_codepoint = 'b', .text = "b", .text_len = 1, .option_as_alt = true });
    const character = "∫";
    self.key(.{ .key_code = 11, .action = .press, .mods = KeyEvent.Mods.alt, .unshifted_codepoint = 'b', .text = character, .text_len = character.len });
    try self.waitForText("1b 62 e2 88 ab", &out);
}

test "scrollback keeps history, and input returns to the live screen" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "seq 1 2000; echo seq-done; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("seq-done", &out);

    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    var bar = self.lockedScrollbar();
    // All 2000 lines are kept, and the view is at the top.
    try std.testing.expect(bar.total >= 2000);
    try std.testing.expectEqual(@as(u64, 0), bar.offset);

    self.write("x");
    bar = self.lockedScrollbar();
    try std.testing.expectEqual(bar.total - bar.len, bar.offset);

    // The scroller dragged to a row puts that row at the top of the view, and the next frame's update says so (#315).
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [1]Match = undefined;
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW, .value = .{ .row = 7 } });
    const update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u64, 7), update.scrollbar.offset);
    try std.testing.expectEqual(bar.total, update.scrollbar.total);
    try std.testing.expectEqual(bar.len, update.scrollbar.len);
}

test "clear erases the scrollback and the screen (#264)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "seq 1 2000; echo seq-done; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("seq-done", &out);

    // Not in the middle of a sequence from the program, which the erase would break.
    self.feed("\x1b[");
    try std.testing.expect(!self.clear(false));
    try std.testing.expect(!self.clear(true));
    self.feed("m");
    try std.testing.expect(self.clear(false));
    try std.testing.expect(self.clear(true));
    const bar = self.lockedScrollbar();
    // Only the screen's rows are left, and none of the output.
    try std.testing.expectEqual(bar.len, bar.total);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "seq-done") == null);
}

test "the shell's clear command leaves nothing in the scrollback (libghostty-vt 1.1)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read _" });
    defer self.destroy();
    for (0..100) |_| self.feed("line\r\n");
    // The command typed at a marked prompt, then what macOS's clear prints while it runs (OSC 133;C).
    self.feed("\x1b]133;A\x07$ \x1b]133;B\x07clear\r\n\x1b]133;C\x07\x1b[3J\x1b[H\x1b[2J");
    const bar = self.lockedScrollbar();
    try std.testing.expectEqual(bar.len, bar.total);
}

test "clear keeps a prompt that is not marked, as bash's, at the top (#275)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'one\\ntwo\\nbash$ '; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("bash$", &out);

    try std.testing.expect(self.clear(true));
    const n = self.plainText(&out) orelse return error.FormatFailed;
    const text = out[0..@min(n, out.len)];
    try std.testing.expect(std.mem.startsWith(u8, text, "bash$"));
    try std.testing.expect(std.mem.indexOf(u8, text, "two") == null);
    self.lock();
    const x = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_X);
    const y = self.get(u16, vt.GHOSTTY_TERMINAL_DATA_CURSOR_Y);
    self.unlock();
    // The cursor stays after the prompt, on the top row.
    try std.testing.expectEqual(@as(u16, "bash$ ".len), x);
    try std.testing.expectEqual(@as(u16, 0), y);
}

test "clear does nothing while a full-screen program shows the alternate screen" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read _" });
    defer self.destroy();
    self.feed("\x1b[?1049h");
    try std.testing.expect(!self.clear(false));
    try std.testing.expect(!self.clear(true));
}

test "the view moves up by prompts that upaa's zsh startup files mark (#265)" {
    const self = try Session.create(.{
        .size = .{ .cols = 80, .rows = 24 },
        .command = "UPAA_ZDOTDIR=\"$PWD/tests/zsh\" ZDOTDIR=\"$PWD/Resources/shell-integration/zsh\" exec zsh -i",
    });
    defer self.destroy();
    var out: [8192]u8 = undefined;
    try self.waitForPrompt(80, &out);
    // Enough output to push the command's prompt into the scrollback. The shell computes the last line, so that it
    // is told apart from the echo of the command, which shows before the output.
    self.write("seq 1 100; echo seq-done-$((40+2))\n");
    try self.waitForText("seq-done-42", &out);

    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT, .value = .{ .delta_prompt = -2 } });
    const bar = self.lockedScrollbar();
    try std.testing.expect(bar.offset < bar.total - bar.len);
}

/// The scroller's rows, read under the lock.
fn lockedScrollbar(self: *Session) vt.GhosttyTerminalScrollbar {
    self.lock();
    defer self.unlock();
    return self.get(vt.GhosttyTerminalScrollbar, vt.GHOSTTY_TERMINAL_DATA_SCROLLBAR);
}

fn pointerAt(kind: Pointer.Kind, col: u32, row: u32, time_ms: u64) Pointer {
    // A 10 x 20 pixel cell on an 80 x 24 grid, pointing at the middle of the cell.
    return .{
        .kind = kind,
        .x = @floatFromInt(col * 10 + 5),
        .y = @floatFromInt(row * 20 + 10),
        .time_ns = time_ms * std.time.ns_per_ms,
        .repeat_interval_ns = 500 * std.time.ns_per_ms,
        .repeat_distance = 10,
        .cols = 80,
        .rows = 24,
        .cell_width = 10,
        .cell_height = 20,
        .screen_width = 800,
        .screen_height = 480,
    };
}

test "mouse gestures select words, ranges and everything" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'hello world\\nsecond line\\n    indented line\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("indented line", &out);

    try std.testing.expectEqual(@as(?usize, 0), self.selectionText(&out));

    // A double click selects the word under the pointer.
    _ = self.select(pointerAt(.press, 7, 0, 1000));
    _ = self.select(pointerAt(.release, 7, 0, 1000));
    _ = self.select(pointerAt(.press, 7, 0, 1100));
    _ = self.select(pointerAt(.release, 7, 0, 1100));
    try std.testing.expectEqualStrings("world", out[0..self.selectionText(&out).?]);

    // A triple click selects the whole line, its indentation included (libghostty-vt 1.1).
    for (0..3) |click| {
        _ = self.select(pointerAt(.press, 7, 2, 3000 + 100 * click));
        _ = self.select(pointerAt(.release, 7, 2, 3000 + 100 * click));
    }
    try std.testing.expectEqualStrings("    indented line", out[0..self.selectionText(&out).?]);

    // Dragging selects from the press to the pointer, across lines. libghostty-vt includes the cell under the
    // pointer only once the pointer is past its middle, so ending in the middle of cell 6 selects "second".
    _ = self.select(pointerAt(.press, 0, 0, 5000));
    _ = self.select(pointerAt(.drag, 6, 1, 5000));
    _ = self.select(pointerAt(.release, 6, 1, 5000));
    try std.testing.expectEqualStrings("hello world\nsecond", out[0..self.selectionText(&out).?]);

    // A plain click clears the selection.
    _ = self.select(pointerAt(.press, 3, 3, 9000));
    _ = self.select(pointerAt(.release, 3, 3, 9000));
    try std.testing.expectEqual(@as(?usize, 0), self.selectionText(&out));

    self.selectAll();
    const all = out[0..self.selectionText(&out).?];
    try std.testing.expect(std.mem.indexOf(u8, all, "hello world\nsecond line") != null);
}

test "lookUpAt gives the selected text under the pointer, or else the word there, and where it begins" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf 'hello world: again\\nsecond line\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("second line", &out);
    var start: vt.GhosttyPointCoordinate = undefined;

    // The word, without the colon after it, from its first cell.
    try std.testing.expectEqualStrings("world", out[0..self.lookUpAt(pointerAt(.press, 8, 0, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u16, 6), start.x);
    try std.testing.expectEqual(@as(u32, 0), start.y);

    // A selection on one row, dragged backward: all of it when the pointer is on it, from where it begins on screen.
    _ = self.select(pointerAt(.press, 6, 1, 5000));
    _ = self.select(pointerAt(.drag, 0, 1, 5000));
    _ = self.select(pointerAt(.release, 0, 1, 5000));
    const selected = try alloc.dupe(u8, out[0..self.selectionText(&out).?]);
    defer alloc.free(selected);
    try std.testing.expectEqualStrings(selected, out[0..self.lookUpAt(pointerAt(.press, 2, 1, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u32, 1), start.y);
    try std.testing.expect(std.mem.startsWith(u8, "second line"[start.x..], selected));
    // Off the selection, the word there.
    try std.testing.expectEqualStrings("again", out[0..self.lookUpAt(pointerAt(.press, 14, 0, 0), &out, &start)]);
    try std.testing.expect(self.hasSelection());
    // On a selection over two rows, the word there, as one line of text cannot lie over both.
    _ = self.select(pointerAt(.press, 0, 0, 9000));
    _ = self.select(pointerAt(.drag, 6, 1, 9000));
    _ = self.select(pointerAt(.release, 6, 1, 9000));
    try std.testing.expectEqualStrings("hello", out[0..self.lookUpAt(pointerAt(.press, 2, 0, 0), &out, &start)]);
    try std.testing.expectEqual(@as(u16, 0), start.x);
    // Nothing in an empty cell.
    try std.testing.expectEqual(@as(usize, 0), self.lookUpAt(pointerAt(.press, 40, 5, 0), &out, &start));
}

test "linkAt gives a hyperlink's target, or the word under the pointer with a wrapped line joined" {
    // 20 columns, so the address wraps onto the second row.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\ \"quoted\"\\n[a.b](c.d) [::1]\\n'; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);

    try std.testing.expectEqualStrings("https://example.com/a/long/path", out[0..self.linkAt(pointerAt(.press, 2, 1, 0), &out)]);
    try std.testing.expectEqualStrings("https://example.com/a/long/path", out[0..self.linkAt(pointerAt(.press, 6, 0, 0), &out)]);
    try std.testing.expectEqualStrings("see", out[0..self.linkAt(pointerAt(.press, 1, 0, 0), &out)]);
    try std.testing.expectEqualStrings("https://example.com/b", out[0..self.linkAt(pointerAt(.press, 2, 2, 0), &out)]);
    // Not the quote marks around a word.
    try std.testing.expectEqualStrings("quoted", out[0..self.linkAt(pointerAt(.press, 9, 2, 0), &out)]);
    // Of a Markdown link, the text or the target, whichever is clicked.
    try std.testing.expectEqualStrings("a.b", out[0..self.linkAt(pointerAt(.press, 2, 3, 0), &out)]);
    try std.testing.expectEqualStrings("(c.d)", out[0..self.linkAt(pointerAt(.press, 7, 3, 0), &out)]);
    // Not elsewhere, where square brackets can be part of an address.
    try std.testing.expectEqualStrings("[::1]", out[0..self.linkAt(pointerAt(.press, 13, 3, 0), &out)]);
    // Nothing in an empty cell, and the full length when out is too short.
    try std.testing.expectEqual(@as(usize, 0), self.linkAt(pointerAt(.press, 15, 4, 0), &out));
    try std.testing.expectEqual(@as(usize, "https://example.com/b".len), self.linkAt(pointerAt(.press, 2, 2, 0), out[0..0]));
}

test "underlineLink marks the address under the pointer, across a wrap, in a hyperlink, or within its word" {
    // The same screen as the linkAt test: the address wraps onto the second row.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\ \"quoted\"\\n[a.b](c.d) [::1]\\n'; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);

    const span = struct {
        fn of(x0: u16, y0: u32, x1: u16, y1: u32) ?Match {
            return .{ .start = .{ .x = x0, .y = y0 }, .end = .{ .x = x1, .y = y1 } };
        }
    }.of;
    try std.testing.expect(self.underlineLink(pointerAt(.press, 6, 0, 0), "https://example.com/a/long/path"));
    try std.testing.expectEqual(span(4, 0, 14, 1), self.underlined_link);
    // The same again changes nothing.
    try std.testing.expect(!self.underlineLink(pointerAt(.press, 2, 1, 0), "https://example.com/a/long/path"));
    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 2, 0), "https://example.com/b"));
    try std.testing.expectEqual(span(0, 2, 4, 2), self.underlined_link);
    // All of the hyperlink, whatever part of its target the address is.
    try std.testing.expect(!self.underlineLink(pointerAt(.press, 1, 2, 0), "example.com"));
    // Only the address, not the parentheses of a Markdown link around it.
    try std.testing.expect(self.underlineLink(pointerAt(.press, 7, 3, 0), "c.d"));
    try std.testing.expectEqual(span(6, 3, 8, 3), self.underlined_link);
    // An address that is not there, and no pointer, take it off.
    try std.testing.expect(self.underlineLink(pointerAt(.press, 1, 0, 0), "c.d"));
    try std.testing.expectEqual(@as(?Match, null), self.underlined_link);
    _ = self.underlineLink(pointerAt(.press, 6, 0, 0), "https://example.com/a/long/path");
    try std.testing.expect(self.underlineLink(null, ""));
    try std.testing.expectEqual(@as(?Match, null), self.underlined_link);
}

test "underlineLink marks the part in view of a long address that runs on above or below the view" {
    // 5020 bytes on 80 columns: rows 0 to 62 of the screen, the last up to column 59, then "ready" and the cursor's
    // row. The view of 6 rows shows rows 59 to 64, so the address starts in the scrollback.
    const zeros: [5000]u8 = @splat('0');
    const address = "https://example.com/" ++ &zeros;
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 6 }, .command = "printf 'https://example.com/%05000d\\n' 0; echo ready; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);

    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 0, 0), address));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 59, .y = 3 } }), self.underlined_link);
    // At the top of the scrollback, the address runs on below the view.
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP, .value = .{ .delta = 0 } });
    try std.testing.expect(self.underlineLink(pointerAt(.press, 2, 0, 0), address));
    try std.testing.expectEqual(@as(?Match, .{ .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 79, .y = 5 } }), self.underlined_link);
}

test "paste sends safe text, and holds back text that could run a command" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "read a; read b; echo \"got:$a/$b\"; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    try std.testing.expectEqual(PasteResult.pasted, self.paste("one", false));
    // A line break would press Enter, so it is rejected until the user agrees.
    try std.testing.expectEqual(PasteResult.rejected, self.paste("\ntwo\n", false));
    try std.testing.expectEqual(PasteResult.pasted, self.paste("\ntwo\n", true));
    try self.waitForText("got:one/two", &out);
}

test "the find bar's search finds the matches in view and moves between them" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo one-upaa two-upaa; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("two-upaa", &out);

    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [8]Match = undefined;
    var selected: usize = 0;

    // ASCII letters match either case. The newest match is selected first.
    self.find("UPAA");
    var update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 2), update.matches);
    try std.testing.expectEqual(@as(usize, 2), self.findCount(&selected));
    try std.testing.expectEqual(@as(usize, 1), selected);
    try std.testing.expect(matches[0].selected != matches[1].selected);
    const first = if (matches[0].selected) matches[0] else matches[1];
    try std.testing.expectEqual(@as(u16, 4), first.end.x - first.start.x + 1);

    // Next goes to the other one; the count stays.
    self.findNext(false);
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 2), self.findCount(&selected));
    try std.testing.expectEqual(@as(usize, 2), selected);
    const second = if (matches[0].selected) matches[0] else matches[1];
    try std.testing.expect(!std.meta.eql(first.start, second.start));

    self.find("");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(usize, 0), update.matches);
    try std.testing.expectEqual(@as(usize, 0), self.findCount(&selected));
}

test "the screen stays while a program holds it (synchronized output), for hold_limit_ms at most (#311)" {
    // The program prints nothing by itself, so the test feeds the terminal what one would.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "read _" });
    defer self.destroy();
    var state: vt.GhosttyRenderState = null;
    try std.testing.expectEqual(vt.GHOSTTY_SUCCESS, vt.ghostty_render_state_new(null, &state));
    defer vt.ghostty_render_state_free(state);
    var matches: [1]Match = undefined;
    // Whether the render state took a changed screen since the last look.
    const Screen = struct {
        fn changed(of: vt.GhosttyRenderState) bool {
            var dirty: vt.GhosttyRenderStateDirty = vt.GHOSTTY_RENDER_STATE_DIRTY_FALSE;
            _ = vt.ghostty_render_state_get(of, vt.GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty);
            _ = vt.ghostty_render_state_clean(of);
            return dirty != vt.GHOSTTY_RENDER_STATE_DIRTY_FALSE;
        }
    };

    // A hold that began before the render state had any screen does not leave it empty.
    self.feed("\x1b[?2026hfirst");
    var update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));
    self.feed("\x1b[?2026l");
    _ = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    _ = Screen.changed(state);

    // Half of the next screen is drawn: the one shown stays.
    self.feed("\x1b[?2026h\x1b[2J\x1b[Hsec");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expect(update.hold_ms > 0 and update.hold_ms <= hold_limit_ms);
    try std.testing.expect(!Screen.changed(state));

    // The program lets go, and the whole screen comes.
    self.feed("ond\x1b[?2026l");
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));

    // A program that never lets go holds the screen only as long as it may. Then the mode is off again, so its next
    // hold counts.
    self.feed("\x1b[?2026hthird");
    self.hold_started_ms.? -= hold_limit_ms;
    update = self.updateRenderState(state, &matches) orelse return error.UpdateFailed;
    try std.testing.expectEqual(@as(u32, 0), update.hold_ms);
    try std.testing.expect(Screen.changed(state));
    try std.testing.expectEqual(@as(?u64, null), self.hold_started_ms);
    self.feed("\x1b[?2026h");
    try std.testing.expect(self.hold_started_ms != null);

    // A resize ends a hold, so the screen comes in its new size.
    self.resize(.{ .cols = 30, .rows = 3 }, 8, 16);
    try std.testing.expectEqual(@as(?u64, null), self.hold_started_ms);
}

test "newText joins a wrapped address, keeps a hyperlink's target, next time leaves out what scrolled up before, and then gives nothing" {
    // 20 columns, so the address wraps, and 3 rows, so the first lines go up into the scrollback.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "printf 'see https://example.com/a/long/path\\n\\033]8;;https://example.com/b\\033\\\\label\\033]8;;\\033\\\\\\n'; echo upaa-first; read _; echo upaa-second; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("upaa-first", &out);

    var text: [8192]u8 = undefined;
    var n = self.newText(&text);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "https://example.com/a/long/path") != null);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "\x1b]8;;https://example.com/b") != null);

    self.write("\n");
    try self.waitForText("upaa-second", &out);
    n = self.newText(&text);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "upaa-second") != null);
    try std.testing.expect(std.mem.indexOf(u8, text[0..n], "long/path") == null);
    // Nothing printed since.
    try std.testing.expectEqual(@as(usize, 0), self.newText(&text));
}

test "history keeps the screen with its colors, cut at a line, and a new session shows it before the shell's output" {
    // The red runs over two lines.
    const self = try Session.create(.{ .size = .{ .cols = 20, .rows = 3 }, .command = "printf 'upaa-old-1\\n\\033[31mupaa-red\\nupaa-old-3\\033[0m\\n'; read _" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("upaa-old-3", &out);

    var screen: [4096]u8 = undefined;
    const n = self.history(&screen);
    // The first line went up into the scrollback, and still comes; the red one keeps its color.
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "upaa-old-1") != null);
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "upaa-red") != null);
    try std.testing.expect(std.mem.indexOf(u8, screen[0..n], "\x1b[") != null);

    // What does not fit leaves out whole lines from the start, and the line kept is still red.
    const line = std.mem.lastIndexOf(u8, screen[0..std.mem.indexOf(u8, screen[0..n], "upaa-old-3").?], "\r\n").?;
    var short: [4096]u8 = undefined;
    const m = self.history(short[0 .. n - line + 1]);
    const kept = std.mem.indexOf(u8, short[0..m], "upaa-old-3") orelse return error.Missing;
    try std.testing.expect(std.mem.indexOf(u8, short[0..m], "upaa-red") == null);
    // A style other than the reset comes before it.
    try std.testing.expect(std.mem.count(u8, short[0..kept], "\x1b[") > std.mem.count(u8, short[0..kept], "\x1b[0m"));

    const again = try Session.create(.{ .size = .{ .cols = 20, .rows = 6 }, .command = "echo upaa-new; read _", .screen = screen[0..n] });
    defer again.destroy();
    try again.waitForText("upaa-new", &out);
    const text = again.plainText(&out) orelse return error.FormatFailed;
    const old = std.mem.indexOf(u8, out[0..text], "upaa-old-3") orelse return error.Missing;
    try std.testing.expect(old < std.mem.indexOf(u8, out[0..text], "upaa-new").?);
}

test "mouse events go to programs that ask for them" {
    // Turn on button tracking with SGR encoding, then echo whatever arrives.
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "printf '\\033[?1000h\\033[?1006h'; echo ready; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);
    try std.testing.expect(self.wantsMouse());

    var press = pointerAt(.press, 2, 3, 0);
    press.button = 1;
    self.reportMouse(press);
    // Left button pressed on column 3, row 4 (1-based). The terminal echoes the escape as ^[.
    try self.waitForText("[<0;3;4M", &out);
}

test "a program that asks is told when the pane takes the keyboard and gives it up (#312)" {
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo ready; read _; printf '\\033[?1004h'; echo asked; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;
    try self.waitForText("ready", &out);

    // Before the program asks, nothing is sent. A report would be echoed above "asked", the escape as ^[.
    self.reportFocus(true);
    self.write("\n");
    try self.waitForText("asked", &out);
    const n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..@min(n, out.len)], "[I") == null);

    self.reportFocus(true);
    try self.waitForText("[I", &out);
    self.reportFocus(false);
    try self.waitForText("[O", &out);
}

test "the wheel sends up and down keys to a full-screen program that does not ask for the mouse (#310)" {
    // Each step waits for a line, which the terminal echoes with what the wheel sent before it (an escape as ^[).
    const self = try Session.create(.{ .size = .{ .cols = 80, .rows = 24 }, .command = "echo upaa-primary; read _; printf '\\033[?1049h'; echo upaa-alternate; read _; printf '\\033[?1h'; echo upaa-application; read _; printf '\\033[?1007l'; echo upaa-off; read _; printf '\\033[?1007h\\033[?1000h'; echo upaa-mouse; read _; echo upaa-end; cat" });
    defer self.destroy();
    var out: [4096]u8 = undefined;

    // On the primary screen it scrolls the view and sends nothing.
    try self.waitForText("upaa-primary", &out);
    self.wheel(-1);
    self.write("upaa-typed");
    try self.waitForText("upaa-typed", &out);
    var n = self.plainText(&out) orelse return error.FormatFailed;
    try std.testing.expect(std.mem.indexOf(u8, out[0..n], "^[") == null);
    self.write("\n");
    try self.waitForText("upaa-alternate", &out);

    self.wheel(-2);
    self.wheel(1);
    try self.waitForText("^[[A^[[A^[[B", &out);
    self.write("\n");
    try self.waitForText("upaa-application", &out);

    // With the cursor keys in application mode.
    self.wheel(-1);
    self.wheel(1);
    try self.waitForText("^[OA^[OB", &out);
    self.write("\n");
    try self.waitForText("upaa-off", &out);

    // Not when the program turned alternate scroll off, or asks for the mouse.
    self.wheel(-1);
    self.write("\n");
    try self.waitForText("upaa-mouse", &out);
    self.wheel(-1);
    self.write("\n");
    try self.waitForText("upaa-end", &out);
    n = self.plainText(&out) orelse return error.FormatFailed;
    // Three from the first step, two from the second.
    try std.testing.expectEqual(@as(usize, 5), std.mem.count(u8, out[0..n], "^["));
}
