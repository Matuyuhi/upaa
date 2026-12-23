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
const keymap = @import("keymap.zig");
const Config = @import("../Config.zig");
const clock = @import("../clock.zig");
const version = @import("../version.zig");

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
    /// A command typed at the shell's prompt ended, in zsh and fish: what was typed (UTF-8, its start when it is long),
    /// valid only during the call, its exit code and how long it ran. Or one started: typed_ptr is null then. Called
    /// from the read thread with the lock held.
    on_command: ?*const fn (userdata: ?*anyopaque, typed_ptr: ?[*]const u8, typed_len: usize, code: i32, ran_ms: u64) callconv(.c) void = null,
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
    /// GhosttyMouseButton (1 left, 2 right, 3 middle, 4 to 7 wheel up, down, left, right). Only used for reporting.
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
    var unknown_max: usize = @max(jobs_sequence_max, ShellCommand.sequence_max);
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

/// Sends a mouse event to the program in the format and mode it asked for. A wheel step is a press of button 4 to 7.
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

pub fn lock(self: *Session) void {
    _ = std.c.pthread_mutex_lock(&self.mutex);
}

pub fn unlock(self: *Session) void {
    _ = std.c.pthread_mutex_unlock(&self.mutex);
}

/// Writes directly to the terminal and signals that the screen changed.
pub fn feed(self: *Session, bytes: []const u8) void {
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

/// How long after the last output the scrollback is compressed. Longer than the pauses of a program that is still
/// printing, so that it does not wait for the lock.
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
        }
        if (fds[0].revents & c.POLLOUT != 0) self.outbox.flush(self.pty);
        if (fds[0].revents & ~@as(c_short, c.POLLOUT) == 0) continue;

        const n = c.read(self.pty.master, &buf, buf.len);
        if (n < 0 and (std.c._errno().* == c.EINTR or std.c._errno().* == c.EAGAIN)) continue;
        // When the child exits, read returns 0 or EIO.
        if (n <= 0) break;

        _ = self.received.fetchAdd(@intCast(n), .monotonic);
        self.feed(self.withoutTypedEcho(buf[0..@intCast(n)]));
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
pub fn onClipboardRead(_: vt.GhosttyTerminal, userdata: ?*anyopaque, request: [*c]const vt.GhosttyClipboardRead) callconv(.c) void {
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
pub const xtversion: []const u8 = "upaa " ++ version.current;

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
/// The longest report of jobs, with the shell's key, room for max_job_pids process IDs and their commas. One that is
/// longer than the terminal keeps comes cut, and counts as no report.
const jobs_sequence_max = jobs_prefix.len + @sizeOf(ShellCommand.Key) + 1 + max_job_pids * (pid_digits + 1);

/// Takes the process IDs of the jobs (OSC 7385;jobs=key;pid,pid,...) and what the shell runs (ShellCommand) from upaa's
/// zsh and fish startup files, and ignores any other sequence, as one without the shell's key. Called from inside
/// ghostty_terminal_vt_write, so the mutex is already held.
fn onUnknownSequence(_: vt.GhosttyTerminal, userdata: ?*anyopaque, sequence: [*c]const vt.GhosttyTerminalUnknownSequence) callconv(.c) void {
    const self: *Session = @ptrCast(@alignCast(userdata orelse return));
    if (sequence.*.tag != vt.GHOSTTY_TERMINAL_UNKNOWN_SEQUENCE_OSC) return;
    const osc = sequence.*.value.osc;
    if (osc.content.len == 0) return;
    const content = osc.content.ptr[0..osc.content.len];
    if (self.command.value(content, jobs_prefix)) |list| {
        self.job_count = if (osc.truncated) -1 else parseJobs(list, &self.job_pids);
        return;
    }
    const report = self.command.take(content, clock.nowMs()) orelse return;
    const tell = self.callbacks.on_command orelse return;
    switch (report) {
        .started => tell(self.callbacks.userdata, null, 0, 0, 0),
        .ended => |end| tell(self.callbacks.userdata, end.typed.ptr, end.typed.len, end.code, end.ran_ms),
    }
}

/// Writes the process IDs in a list separated by commas into pids, leaving out 0, which fish gives a job's functions
/// and builtins. Returns how many, or -1 for "-1", which the startup files send while a command runs, and for a list
/// that does not parse or fit.
pub fn parseJobs(list: []const u8, pids: []c.pid_t) i32 {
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
