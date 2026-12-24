//! What goes between a Session's program and the clipboard: pastes, copies, and reads the user is asked about.
const std = @import("std");
const vt = @import("ghostty");
const Session = @import("../Session.zig");
const PasteResult = @import("../PasteResult.zig").PasteResult;

const alloc = std.heap.c_allocator;

/// Pastes text into the shell, framed for the terminal's current mode (bracketed paste when the program asks for it).
/// Text that could run a command by itself (a line break outside bracketed paste, or the end-of-paste sequence) is
/// rejected unless allow_unsafe is set: ask the user, then call again with allow_unsafe.
/// An empty text, for an image alone on the clipboard, is an empty paste to a program that asked for bracketed paste, and
/// nothing to any other (#627).
pub fn paste(self: *Session, text: []const u8, allow_unsafe: bool) PasteResult {
    self.scroll(.{ .tag = vt.GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM, .value = .{ .delta = 0 } });
    self.lock();
    defer self.unlock();

    // The library sends nothing for an empty text.
    if (text.len == 0) {
        if (self.mode(vt.GHOSTTY_MODE_BRACKETED_PASTE)) self.send(.user, empty_paste);
        return .pasted;
    }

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

/// The start and the end of a bracketed paste, with nothing between them.
const empty_paste = "\x1b[200~\x1b[201~";

/// The kind of data upaa pastes and takes as a copy: plain text.
const text_mime = "text/plain";

/// A program copies by itself (OSC 52, as tmux, Neovim and Claude Code do on the far side of ssh, where they cannot
/// reach the Mac's clipboard; also iTerm2's OSC 1337 Copy and Kitty's OSC 5522): gives the text to on_copy, without
/// asking, as Ghostty does by default (clipboard-write = allow), and refuses what copiedText leaves out (#304). A copy
/// for the selection or the primary clipboard, which macOS does not have (Neovim's "*y), arrives too (#318).
/// Called from inside ghostty_terminal_vt_write, so the mutex is already held.
pub fn onClipboardWrite(_: vt.GhosttyTerminal, userdata: ?*anyopaque, request: [*c]const vt.GhosttyClipboardWrite) callconv(.c) void {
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
pub const Refusal = struct {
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
