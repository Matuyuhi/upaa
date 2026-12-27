const std = @import("std");
const Cluster = @import("../term/Cluster.zig");

/// The text an input method composes, and where it goes on the grid: from the cursor's cell on, and on into the next rows
/// where the row is too short (#626). Same layout as UpaaPreedit in Sources/CUpaaCore. Cells are counted over the rows
/// from the top left.
pub const Preedit = extern struct {
    /// UTF-8. null if nothing is composed.
    text: ?[*]const u8 = null,
    len: usize = 0,
    /// The clause being converted, in bytes of text. With a length of 0 none is, and it starts at the insertion point.
    selected_start: usize = 0,
    selected_len: usize = 0,

    pub const Place = struct {
        /// The insertion point, which may be past the last cell of the screen. null while a clause is converted.
        cursor: ?usize,
        /// How many rows the screen moves up to have room for the text at its bottom. The cursor is where it is after that.
        rows_up: usize,
    };

    /// Where the text goes on a screen whose cursor is at start.
    pub fn place(preedit: Preedit, cols: usize, rows: usize, start: usize) Place {
        const cursor = if (preedit.selected_len > 0) null else preedit.cellAt(preedit.selected_start, cols, start);
        var text = preedit.characters(cols, start);
        var last = cursor orelse start;
        while (text.next()) |character| last = @max(last, character.cell + character.width - 1);
        // The row with the cursor stays in view.
        const rows_up = @min(last / cols -| (rows - 1), start / cols);
        return .{ .cursor = if (cursor) |cell| cell - rows_up * cols else null, .rows_up = rows_up };
    }

    /// The cell of the character at the byte at of the text, or the one after its last. The screen has not moved up.
    pub fn cellAt(preedit: Preedit, at: usize, cols: usize, start: usize) usize {
        var text = preedit.characters(cols, start);
        while (text.next()) |character| if (character.start >= at) return character.cell;
        return text.cell;
    }

    /// One, or several that make one, as an emoji with a skin tone.
    pub const Character = struct {
        utf8: []const u8,
        /// Where it starts in the text, in bytes.
        start: usize,
        /// The cell of its left half, and how many cells it takes.
        cell: usize,
        width: usize,
    };

    /// The text's characters on a screen this wide, the first at start. Nothing if the text is not UTF-8.
    pub fn characters(preedit: Preedit, cols: usize, start: usize) Characters {
        const text = if (preedit.text) |text| text[0..preedit.len] else "";
        const view = std.unicode.Utf8View.init(text) catch std.unicode.Utf8View.initComptime("");
        return .{ .text = view.bytes, .cols = cols, .cell = start };
    }

    pub const Characters = struct {
        text: []const u8,
        /// Where the next one starts in the text, in bytes.
        at: usize = 0,
        cols: usize,
        /// Where the next one goes, or the insertion point after the last.
        cell: usize,

        pub fn next(self: *Characters) ?Character {
            while (Cluster.first(self.text[self.at..])) |cluster| {
                const start = self.at;
                self.at += cluster.len;
                // A mark alone is not drawn, nor a wide character in a single column.
                if (cluster.width == 0 or cluster.width > self.cols) continue;
                // A wide one does not go over two rows.
                const col = self.cell % self.cols;
                const cell = if (col + cluster.width > self.cols) self.cell + self.cols - col else self.cell;
                self.cell = cell + cluster.width;
                return .{ .utf8 = self.text[start..self.at], .start = start, .cell = cell, .width = cluster.width };
            }
            return null;
        }
    };

    /// Whether the character is in the clause being converted.
    pub fn selects(preedit: Preedit, character: Character) bool {
        return character.start >= preedit.selected_start and character.start - preedit.selected_start < preedit.selected_len;
    }
};
