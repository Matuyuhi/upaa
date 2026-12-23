const Progress = @import("Progress.zig").Progress;
const Status = @import("Status.zig").Status;
const Need = @import("Need.zig").Need;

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
