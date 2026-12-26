//! One pane's render state, and the font and atlas it shares with the other panes (Font). Builds one frame of cells
//! from the terminal session.
const Renderer = @This();

const std = @import("std");
const vt = @import("ghostty");
const Atlas = @import("../font/Atlas.zig");
const Face = @import("../font/Face.zig");
const Session = @import("../term/Session.zig");
const clock = @import("../clock.zig");
const Cell = @import("Cell.zig").Cell;
const Frame = @import("Frame.zig");
const Mascot = @import("Mascot.zig");
const Preedit = @import("Preedit.zig").Preedit;
const ScreenText = @import("ScreenText.zig").ScreenText;

const alloc = std.heap.c_allocator;

font: *Font,
state: vt.GhosttyRenderState,
frame: Frame,
/// null when the mascot is not drawn (turned off in the config, in every pane of a window but one, and in snapshots).
mascot: ?Mascot,
/// Whether typing goes to this pane. Where it does not, the cursor is a hollow box (Frame.build).
focused: bool = true,
/// Grid size of the last frame, to tell whether a click hit the mascot, and the cell of its cursor (preeditCell).
cols: u16 = 0,
rows: u16 = 0,
cursor: ?usize = null,

/// A font and its glyph atlas, shared by the renderers of every pane that draws with it (#133), so each glyph is
/// drawn once and kept once.
pub const Font = struct {
    face: Face,
    atlas: Atlas,
    /// When a full atlas was last cleared (clock.nowMs).
    cleared_ms: u64 = 0,

    /// A full atlas is cleared at most this often.
    pub const clear_interval_ms = 1000;

    pub fn create(font_name: [*:0]const u8, font_size_px: f64) !*Font {
        const self = try alloc.create(Font);
        errdefer alloc.destroy(self);
        const face = try Face.init(font_name, font_size_px);
        errdefer face.deinit();
        self.* = .{ .face = face, .atlas = try Atlas.init() };
        return self;
    }

    pub fn destroy(self: *Font) void {
        self.atlas.deinit();
        self.face.deinit();
        alloc.destroy(self);
    }

    /// Changes the font (Face.init's names). Keeps the old one if the new one cannot be found.
    pub fn set(self: *Font, font_name: [*:0]const u8, font_size_px: f64) error{FontNotFound}!void {
        const face = try Face.init(font_name, font_size_px);
        self.face.deinit();
        self.face = face;
        self.atlas.clear();
    }
};

/// font must outlive the renderer.
pub fn create(font: *Font) !*Renderer {
    const self = try alloc.create(Renderer);
    errdefer alloc.destroy(self);

    var state: vt.GhosttyRenderState = null;
    if (vt.ghostty_render_state_new(null, &state) != vt.GHOSTTY_SUCCESS) return error.OutOfMemory;
    errdefer vt.ghostty_render_state_free(state);
    const frame = try Frame.init();

    self.* = .{
        .font = font,
        .state = state,
        .frame = frame,
        .mascot = null,
    };
    return self;
}

pub fn destroy(self: *Renderer) void {
    self.frame.deinit();
    vt.ghostty_render_state_free(self.state);
    alloc.destroy(self);
}

/// Writes the session's current screen to out. preedit is the text being composed.
pub fn buildFrame(self: *Renderer, session: *Session, preedit: Preedit, out: []Cell) Frame.Info {
    // Matches past this many in view are not marked.
    var matches: [512]Session.Match = undefined;
    const update = session.updateRenderState(self.state, &matches) orelse return .{};
    defer _ = vt.ghostty_render_state_clean(self.state);
    var info = self.build(preedit, matches[0..update.matches], update.link, out);
    // The panes have filled the atlas with glyphs, so it starts again with what this screen shows. The other panes
    // draw theirs again in their next frames, which build every cell. What still does not fit stays blank until the
    // next clear, so a screen too big for the atlas, or panes too big for it together, do not clear it on every frame.
    if (self.font.atlas.full) {
        const now = clock.nowMs();
        if (now - self.font.cleared_ms >= Font.clear_interval_ms) {
            self.font.atlas.clear();
            self.font.cleared_ms = now;
            info = self.build(preedit, matches[0..update.matches], update.link, out);
        }
        self.font.atlas.full = false;
    }
    info.searching = update.searching;
    info.scroll_total = update.scrollbar.total;
    info.scroll_top = update.scrollbar.offset;
    info.scroll_visible = update.scrollbar.len;
    info.next_ms = sooner(info.next_ms, update.hold_ms);
    return info;
}

/// The session's current screen as text (ScreenText.read), whether or not it is drawn.
pub fn screenText(self: *Renderer, session: *Session, out: []u16, starts: []u32) ScreenText {
    _ = session.updateRenderState(self.state, &.{}) orelse return .{};
    defer _ = vt.ghostty_render_state_clean(self.state);
    return .read(&self.frame, self.state, out, starts);
}

/// The shorter of two waits in milliseconds, where 0 is no wait.
fn sooner(a: u32, b: u32) u32 {
    return if (a == 0) b else if (b == 0) a else @min(a, b);
}

fn build(self: *Renderer, preedit: Preedit, matches: []const Session.Match, link: ?Session.Match, out: []Cell) Frame.Info {
    const face = self.font.face;
    const atlas = &self.font.atlas;
    var info = self.frame.build(self.state, face, atlas, preedit, matches, link, self.focused, out);
    self.cols = info.cols;
    self.rows = info.rows;
    self.cursor = if (info.cursor_in_view) @as(usize, info.cursor_row) * info.cols + info.cursor_col else null;
    const cells = out[0..info.cell_count];
    const now = clock.nowMs();
    if (self.frame.blinking) info.next_ms = Frame.blink(cells, now);
    if (info.cell_count == @as(u32, info.cols) * info.rows) {
        if (self.mascot) |mascot| info.next_ms = sooner(info.next_ms, mascot.draw(cells, info.cols, info.rows, info.background, face, atlas, now));
        info.atlas_generation = atlas.generation;
    }
    return info;
}

/// Where the character at the byte at of preedit is, composed over the last frame's screen. null with its cursor out of
/// view.
pub fn preeditCell(self: *const Renderer, preedit: Preedit, at: usize) ?usize {
    const cursor = self.cursor orelse return null;
    const cell = preedit.cellAt(at, self.cols, cursor) - preedit.place(self.cols, self.rows, cursor).rows_up * self.cols;
    return @min(cell, @as(usize, self.cols) * self.rows - 1);
}

/// Turns the mascot on (with its greeting) or off.
pub fn setMascot(self: *Renderer, on: bool) void {
    if (on == (self.mascot != null)) return;
    self.mascot = if (on) .init(clock.nowMs()) else null;
}

/// Something happened in the pane, so the mascot's idle loop goes on for a while longer.
pub fn wakeMascot(self: *Renderer) void {
    if (self.mascot) |*mascot| mascot.wake(clock.nowMs());
}

/// The mascot says words in a bubble beside it, opening its mouth (#262). Nothing when it is not drawn.
pub fn sayMascot(self: *Renderer, words: []const u8) void {
    if (self.mascot) |*mascot| mascot.say(words, clock.nowMs());
}

/// Plays the mascot's greeting again if the cell (col, row) is on it. Returns whether it was.
pub fn pokeMascot(self: *Renderer, col: i32, row: i32) bool {
    if (self.mascot) |*mascot| if (Mascot.covers(self.cols, self.rows, col, row)) {
        mascot.poke(clock.nowMs());
        return true;
    };
    return false;
}
