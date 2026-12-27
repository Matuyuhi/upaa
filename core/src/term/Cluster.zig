//! The characters that the terminal shows as one, such as an emoji and its skin tone, and how many cells it gives them
//! (#698).
const Cluster = @This();

const std = @import("std");
const vt = @import("ghostty");

/// In bytes of UTF-8.
len: usize = 0,
width: u8 = 0,

/// No emoji has as many codepoints. Of letters with more marks, the rest count as another one.
const max_codepoints = 32;

/// The first one of the text, which is UTF-8. null if the text is empty.
pub fn first(text: []const u8) ?Cluster {
    var codepoints: [max_codepoints]u32 = undefined;
    var count: usize = 0;
    var ahead = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (count < codepoints.len) : (count += 1) codepoints[count] = ahead.nextCodepoint() orelse break;
    var cluster: Cluster = .{};
    const taken = vt.ghostty_unicode_grapheme_width(&codepoints, count, &cluster.width);
    if (taken == 0) return null;
    var characters = std.unicode.Utf8View.initUnchecked(text).iterator();
    for (0..taken) |_| cluster.len += characters.nextCodepointSlice().?.len;
    return cluster;
}
