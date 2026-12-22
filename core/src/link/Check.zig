//! Whether a link may open before upaa hands it to the browser (#254): what is wrong with its address, and whether its
//! domain is one the user trusts. Only the address and the trusted domains are read; nothing is looked up on the network.
const std = @import("std");

/// The bytes of a host the result holds, its closing NUL included (a DNS name has at most 253). Same as
/// UPAA_LINK_HOST_CAPACITY in Sources/CUpaaCore.
pub const host_capacity = 256;
/// The bytes of a host's Unicode form, its closing NUL included: each character of a name decodes to at most one
/// character of up to 4 bytes. Same as UPAA_LINK_UNICODE_CAPACITY in Sources/CUpaaCore.
pub const unicode_capacity = 1024;
/// How long a trusted domain is before a host one letter off from it counts as looking like it. A shorter one (x.com)
/// is one letter off from too many others.
const edit_min_length = 8;

/// Same values as UPAA_LINK_* in Sources/CUpaaCore.
pub const Verdict = enum(u8) {
    /// The domain is trusted.
    open = 0,
    /// Nothing is wrong, but the domain is not trusted yet: ask before the first time.
    ask = 1,
    /// The address may not lead where it seems to (reason).
    warn = 2,
    /// The address cannot be opened as a web page (reason).
    refuse = 3,
};
/// Same values as UPAA_LINK_REASON_* in Sources/CUpaaCore.
pub const Reason = enum(u8) {
    none = 0,
    /// Not an address, or one without a host.
    malformed = 1,
    /// Not http or https.
    scheme = 2,
    /// Something before @ that can read as the host (https://github.com@example.com goes to example.com).
    userinfo = 3,
    /// An international domain name, whose letters can pass for others.
    idn = 4,
    /// A host that reads like a trusted domain without being it (Result.trusted).
    look_alike = 5,
};

/// Same layout as UpaaLinkCheck in Sources/CUpaaCore.
pub const Result = extern struct {
    verdict: Verdict = .refuse,
    reason: Reason = .malformed,
    plain_http: bool = false,
    ip_address: bool = false,
    /// The host trust is kept for: lowercase, without a trailing dot or a www. in front. NUL-terminated.
    host: [host_capacity]u8 = @splat(0),
    /// The host's Unicode form when it is an international domain name, else empty. NUL-terminated.
    unicode: [unicode_capacity]u8 = @splat(0),
    /// The trusted domain: the line of the list that covers the host (open), or the domain the host looks like
    /// (look_alike); else empty. NUL-terminated.
    trusted: [host_capacity]u8 = @splat(0),
};

/// Checks url against the trusted domains (one per line; each covers its subdomains).
pub fn run(url: []const u8, trusted: []const u8, out: *Result) void {
    out.* = .{};
    const parts = split(url) catch |err| {
        out.reason = switch (err) {
            error.Malformed => .malformed,
            error.Scheme => .scheme,
        };
        return;
    };
    const host = trustKey(parts.host);
    if (host.len == 0 or host.len >= out.host.len) return;
    for (host, out.host[0..host.len]) |c, *slot| slot.* = std.ascii.toLower(c);
    const key = out.host[0..host.len];
    out.plain_http = std.ascii.eqlIgnoreCase(parts.scheme, "http");
    out.ip_address = isAddress(key);
    const idn = unicodeForm(key, &out.unicode) catch {
        out.host = @splat(0);
        return;
    };

    var lines = std.mem.splitScalar(u8, trusted, '\n');
    while (lines.next()) |line| {
        const domain = trustKey(line);
        // An international domain name is the same domain written in Punycode (xn--) or in Unicode.
        var form: [unicode_capacity]u8 = @splat(0);
        if (domain.len > 0 and (covers(key, domain) or idn and (unicodeForm(domain, &form) catch false) and
            covers(std.mem.sliceTo(&out.unicode, 0), std.mem.sliceTo(&form, 0))))
        {
            out.verdict = .open;
            out.reason = .none;
            if (line.len < out.trusted.len) @memcpy(out.trusted[0..line.len], line);
            return;
        }
    }

    const similar = if (out.ip_address) null else lookAlike(if (idn) std.mem.sliceTo(&out.unicode, 0) else key, trusted);
    if (similar) |domain| @memcpy(out.trusted[0..domain.len], domain);
    out.reason = if (similar != null) .look_alike else if (parts.userinfo) .userinfo else if (idn) .idn else .none;
    out.verdict = if (out.reason == .none) .ask else .warn;
}

/// Whether host is domain or one of its subdomains.
fn covers(host: []const u8, domain: []const u8) bool {
    return std.mem.eql(u8, host, domain) or
        host.len > domain.len and std.mem.endsWith(u8, host, domain) and host[host.len - domain.len - 1] == '.';
}

/// The part of a host trust is kept for: without a trailing dot, and without www. in front of a domain.
pub fn trustKey(host: []const u8) []const u8 {
    var key = host;
    while (key.len > 0 and key[key.len - 1] == '.') key = key[0 .. key.len - 1];
    const www = "www.";
    if (key.len > www.len and std.ascii.eqlIgnoreCase(key[0..www.len], www) and std.mem.indexOfScalar(u8, key[www.len..], '.') != null)
        key = key[www.len..];
    return key;
}

/// Whether host is an IP address: IPv6 in brackets, or only digits and dots.
fn isAddress(host: []const u8) bool {
    if (host[0] == '[') return true;
    for (host) |c| if (c != '.' and !std.ascii.isDigit(c)) return false;
    return true;
}

const Parts = struct {
    scheme: []const u8,
    userinfo: bool,
    host: []const u8,
};

/// An address's scheme, whether it has a userinfo before @, and its host (an IPv6 one in its brackets).
fn split(url: []const u8) error{ Malformed, Scheme }!Parts {
    for (url) |c| if (c <= ' ' or c == std.ascii.control_code.del) return error.Malformed;
    const colon = std.mem.indexOfScalar(u8, url, ':') orelse return error.Malformed;
    const scheme = url[0..colon];
    if (scheme.len == 0 or !std.ascii.isAlphabetic(scheme[0])) return error.Malformed;
    for (scheme) |c| if (!std.ascii.isAlphanumeric(c) and c != '+' and c != '-' and c != '.') return error.Malformed;
    if (!std.ascii.eqlIgnoreCase(scheme, "http") and !std.ascii.eqlIgnoreCase(scheme, "https")) return error.Scheme;
    const slashes = "//";
    const rest = url[colon + 1 ..];
    if (!std.mem.startsWith(u8, rest, slashes)) return error.Malformed;
    const after = rest[slashes.len..];
    const authority = after[0 .. std.mem.indexOfAny(u8, after, "/?#") orelse after.len];
    // Not every program reads a backslash there the same way.
    if (std.mem.indexOfScalar(u8, authority, '\\') != null) return error.Malformed;
    const at = std.mem.lastIndexOfScalar(u8, authority, '@');
    const place = if (at) |i| authority[i + 1 ..] else authority;

    var host = place;
    if (std.mem.startsWith(u8, place, "[")) {
        const close = std.mem.indexOfScalar(u8, place, ']') orelse return error.Malformed;
        host = place[0 .. close + 1];
        for (host[1..close]) |c| if (!std.ascii.isHex(c) and c != ':' and c != '.') return error.Malformed;
    } else {
        host = place[0 .. std.mem.indexOfScalar(u8, place, ':') orelse place.len];
        for (host) |c| if (std.ascii.isAscii(c) and !std.ascii.isAlphanumeric(c) and c != '-' and c != '.' and c != '_') return error.Malformed;
        if (!std.unicode.utf8ValidateSlice(host)) return error.Malformed;
    }
    const port = place[host.len..];
    if (port.len > 0) {
        if (port[0] != ':') return error.Malformed;
        for (port[1..]) |c| if (!std.ascii.isDigit(c)) return error.Malformed;
    }
    if (host.len == 0) return error.Malformed;
    return .{ .scheme = scheme, .userinfo = at != null, .host = host };
}

/// Writes host's Unicode form into out when a label is an international domain name, in Punycode (xn--) or as it is.
/// Returns whether one was; out stays empty otherwise.
fn unicodeForm(host: []const u8, out: *[unicode_capacity]u8) error{Malformed}!bool {
    const ace = "xn--";
    var len: usize = 0;
    var idn = false;
    var labels = std.mem.splitScalar(u8, host, '.');
    var first = true;
    while (labels.next()) |label| : (first = false) {
        // The last byte stays the closing NUL.
        if (!first) {
            if (len + 1 >= out.len) return error.Malformed;
            out[len] = '.';
            len += 1;
        }
        if (label.len > ace.len and std.ascii.eqlIgnoreCase(label[0..ace.len], ace)) {
            idn = true;
            var points: [host_capacity]u21 = undefined;
            for (try decode(label[ace.len..], &points)) |point| {
                const n = std.unicode.utf8CodepointSequenceLength(point) catch return error.Malformed;
                if (len + n >= out.len) return error.Malformed;
                _ = std.unicode.utf8Encode(point, out[len..][0..n]) catch return error.Malformed;
                len += n;
            }
        } else {
            if (len + label.len >= out.len) return error.Malformed;
            for (label) |c| {
                if (!std.ascii.isAscii(c)) idn = true;
            }
            @memcpy(out[len..][0..label.len], label);
            len += label.len;
        }
    }
    if (!idn) @memset(out[0..len], 0);
    return idn;
}

/// Punycode's parameters (RFC 3492, 5).
const puny = .{ .base = 36, .tmin = 1, .tmax = 26, .skew = 38, .damp = 700, .initial_bias = 72, .initial_n = 0x80 };
/// The highest Unicode code point.
const max_code_point = 0x10FFFF;

/// Decodes a Punycode label (without xn--) into out (RFC 3492, 6.2).
fn decode(input: []const u8, out: []u21) error{Malformed}![]u21 {
    var len: usize = 0;
    const basic = std.mem.lastIndexOfScalar(u8, input, '-') orelse 0;
    for (input[0..basic]) |c| {
        if (!std.ascii.isAscii(c) or len == out.len) return error.Malformed;
        out[len] = c;
        len += 1;
    }
    var in: usize = if (basic > 0) basic + 1 else 0;
    var n: u32 = puny.initial_n;
    var i: u32 = 0;
    var bias: u32 = puny.initial_bias;
    while (in < input.len) {
        const old_i = i;
        var w: u32 = 1;
        var k: u32 = puny.base;
        while (true) : (k += puny.base) {
            if (in >= input.len) return error.Malformed;
            const digit = digitValue(input[in]) orelse return error.Malformed;
            in += 1;
            i = std.math.add(u32, i, std.math.mul(u32, digit, w) catch return error.Malformed) catch return error.Malformed;
            const t: u32 = if (k <= bias) puny.tmin else if (k >= bias + puny.tmax) puny.tmax else k - bias;
            if (digit < t) break;
            w = std.math.mul(u32, w, puny.base - t) catch return error.Malformed;
        }
        const count: u32 = @intCast(len + 1);
        bias = adapt(i - old_i, count, old_i == 0);
        n = std.math.add(u32, n, i / count) catch return error.Malformed;
        i %= count;
        if (len == out.len or n > max_code_point) return error.Malformed;
        std.mem.copyBackwards(u21, out[i + 1 .. len + 1], out[i..len]);
        out[i] = @intCast(n);
        len += 1;
        i += 1;
    }
    return out[0..len];
}

fn adapt(delta_in: u32, points: u32, first: bool) u32 {
    var delta = if (first) delta_in / puny.damp else delta_in / 2;
    delta += delta / points;
    var k: u32 = 0;
    while (delta > ((puny.base - puny.tmin) * puny.tmax) / 2) : (k += puny.base) delta /= puny.base - puny.tmin;
    return k + (puny.base - puny.tmin + 1) * delta / (delta + puny.skew);
}

fn digitValue(c: u8) ?u32 {
    return switch (c) {
        'a'...'z' => c - 'a',
        'A'...'Z' => c - 'A',
        '0'...'9' => c - '0' + ('z' - 'a' + 1),
        else => null,
    };
}

/// The trusted domain that host reads like, if any: the same letters once look-alikes are folded together (skeleton),
/// or, for a long enough domain, one letter changed, added, left out or swapped with the next.
fn lookAlike(host: []const u8, trusted: []const u8) ?[]const u8 {
    var host_letters: [unicode_capacity]u8 = undefined;
    var domain_letters: [unicode_capacity]u8 = undefined;
    var lines = std.mem.splitScalar(u8, trusted, '\n');
    while (lines.next()) |line| {
        const domain = trustKey(line);
        if (domain.len == 0 or domain.len >= host_capacity) continue;
        // As many labels from the end as the domain has, so that login.gihtub.com reads against github.com.
        const tail = lastLabels(host, std.mem.count(u8, domain, ".") + 1) orelse continue;
        const a = skeleton(tail, &host_letters);
        const b = skeleton(domain, &domain_letters);
        if (std.mem.eql(u8, a, b) or domain.len >= edit_min_length and withinOneEdit(a, b)) return domain;
    }
    return null;
}

/// The last count labels of host, or null when it has fewer.
fn lastLabels(host: []const u8, count: usize) ?[]const u8 {
    var start = host.len;
    var dots: usize = 0;
    while (start > 0) {
        start -= 1;
        if (host[start] != '.') continue;
        dots += 1;
        if (dots == count) return host[start + 1 ..];
    }
    return if (dots + 1 == count) host else null;
}

/// text with the letters that pass for others written as one: accented Latin letters as the plain letter, Cyrillic and
/// Greek ones that look Latin as that letter, 0 as o, 1 and i as l, rn as m and vv as w.
fn skeleton(text: []const u8, out: *[unicode_capacity]u8) []const u8 {
    const view = std.unicode.Utf8View.init(text) catch return text;
    var points = view.iterator();
    var len: usize = 0;
    while (points.nextCodepoint()) |point| {
        const plain = plainLetter(point);
        if (plain > std.math.maxInt(u7)) {
            const n = std.unicode.utf8CodepointSequenceLength(plain) catch return text;
            if (len + n > out.len) return text;
            _ = std.unicode.utf8Encode(plain, out[len..][0..n]) catch return text;
            len += n;
            continue;
        }
        const letter: u8 = switch (plain) {
            '0' => 'o',
            '1', 'i' => 'l',
            else => @intCast(plain),
        };
        const last: u8 = if (len > 0) out[len - 1] else 0;
        if (last == 'r' and letter == 'n') {
            out[len - 1] = 'm';
        } else if (last == 'v' and letter == 'v') {
            out[len - 1] = 'w';
        } else {
            if (len == out.len) return text;
            out[len] = letter;
            len += 1;
        }
    }
    return out[0..len];
}

/// The plain lowercase Latin letter point passes for, or point itself.
fn plainLetter(point: u21) u21 {
    if (point <= std.math.maxInt(u7)) return std.ascii.toLower(@intCast(point));
    if (point >= latin_start and point - latin_start < latin_letters.len and latin_letters[point - latin_start] != '?')
        return latin_letters[point - latin_start];
    for (confusables) |pair| if (pair[0] == point) return pair[1];
    return point;
}

/// The plain letter of each of U+00C0 to U+017F (Latin-1 and Latin Extended-A), ? where there is none.
const latin_start = 0xC0;
const latin_letters = "aaaaaa?ceeeeiiii?nooooo?ouuuuy??aaaaaa?ceeeeiiii?nooooo?ouuuuy?yaaaaaaccccccccddddeeeeeeeeeegggggggghhhhiiiiiiiiii??jjkkkllllllllllnnnnnn???oooooo??rrrrrrssssssssttttttuuuuuuuuuuuuwwyyyzzzzzz?";

/// Cyrillic, Greek and IPA letters that look like a Latin one.
const confusables = [_]struct { u21, u8 }{
    .{ 0x0430, 'a' }, .{ 0x0441, 'c' }, .{ 0x0501, 'd' }, .{ 0x0435, 'e' }, .{ 0x0261, 'g' }, .{ 0x04BB, 'h' },
    .{ 0x0456, 'i' }, .{ 0x0458, 'j' }, .{ 0x043A, 'k' }, .{ 0x04CF, 'l' }, .{ 0x043E, 'o' }, .{ 0x0440, 'p' },
    .{ 0x051B, 'q' }, .{ 0x0455, 's' }, .{ 0x0443, 'y' }, .{ 0x0445, 'x' }, .{ 0x051D, 'w' }, .{ 0x03B1, 'a' },
    .{ 0x03B9, 'i' }, .{ 0x03BA, 'k' }, .{ 0x03BD, 'v' }, .{ 0x03BF, 'o' }, .{ 0x03C1, 'p' }, .{ 0x03C5, 'u' },
    .{ 0x03C7, 'x' },
};

/// Whether a and b differ by at most one letter changed, added, left out, or swapped with the next.
fn withinOneEdit(a: []const u8, b: []const u8) bool {
    var front: usize = 0;
    while (front < a.len and front < b.len and a[front] == b[front]) front += 1;
    var back: usize = 0;
    while (back < a.len - front and back < b.len - front and a[a.len - 1 - back] == b[b.len - 1 - back]) back += 1;
    const left_a = a.len - front - back;
    const left_b = b.len - front - back;
    if (left_a <= 1 and left_b <= 1) return true;
    return left_a == 2 and left_b == 2 and a[front] == b[front + 1] and a[front + 1] == b[front];
}

fn check(url: []const u8, trusted: []const u8) Result {
    var result: Result = undefined;
    run(url, trusted, &result);
    return result;
}

fn expectCheck(url: []const u8, trusted: []const u8, verdict: Verdict, reason: Reason, host: []const u8) !Result {
    const result = check(url, trusted);
    try std.testing.expectEqual(verdict, result.verdict);
    try std.testing.expectEqual(reason, result.reason);
    try std.testing.expectEqualStrings(host, std.mem.sliceTo(&result.host, 0));
    return result;
}

test "addresses that are not web pages are refused" {
    _ = try expectCheck("javascript:alert(1)", "", .refuse, .scheme, "");
    _ = try expectCheck("file:///etc/passwd", "", .refuse, .scheme, "");
    _ = try expectCheck("https://", "", .refuse, .malformed, "");
    _ = try expectCheck("https:example.com", "", .refuse, .malformed, "");
    _ = try expectCheck("https://exa mple.com/", "", .refuse, .malformed, "");
    _ = try expectCheck("https://example.com:80x/", "", .refuse, .malformed, "");
    _ = try expectCheck("https://exa%6dple.com/", "", .refuse, .malformed, "");
    _ = try expectCheck("https://xn--zz.com/", "", .refuse, .malformed, "");
    _ = try expectCheck("https://[::1/", "", .refuse, .malformed, "");
}

test "a domain not trusted yet is asked about, by the host trust is kept for" {
    _ = try expectCheck("https://docs.example.dev/guide?x=1#y", "", .ask, .none, "docs.example.dev");
    _ = try expectCheck("HTTPS://WWW.Example.com./", "", .ask, .none, "example.com");
    _ = try expectCheck("https://www.com/", "", .ask, .none, "www.com");
    const http = try expectCheck("http://192.168.1.10:8080/", "", .ask, .none, "192.168.1.10");
    try std.testing.expect(http.plain_http and http.ip_address);
    const v6 = try expectCheck("https://[::1]:8443/", "", .ask, .none, "[::1]");
    try std.testing.expect(!v6.plain_http and v6.ip_address);
}

test "a trusted domain opens, with its subdomains" {
    const trusted = "github.com\nwww.notion.so\n192.168.1.10";
    _ = try expectCheck("https://github.com/Matuyuhi/upaa", trusted, .open, .none, "github.com");
    _ = try expectCheck("https://gist.github.com/a", trusted, .open, .none, "gist.github.com");
    const notion = try expectCheck("https://notion.so/page", trusted, .open, .none, "notion.so");
    try std.testing.expectEqualStrings("www.notion.so", std.mem.sliceTo(&notion.trusted, 0));
    _ = try expectCheck("http://192.168.1.10:8080/", trusted, .open, .none, "192.168.1.10");
    _ = try expectCheck("https://notgithub.com/", trusted, .ask, .none, "notgithub.com");
    _ = try expectCheck("https://github.com.example.io/", trusted, .ask, .none, "github.com.example.io");
    // An international domain name, trusted in one form, opens in the other.
    _ = try expectCheck("https://xn--bcher-kva.example/", "bücher.example", .open, .none, "xn--bcher-kva.example");
    _ = try expectCheck("https://shop.bücher.example/", "xn--bcher-kva.example", .open, .none, "shop.bücher.example");
}

test "what can hide the real host is warned about" {
    _ = try expectCheck("https://github.com@example.com/", "github.com", .warn, .userinfo, "example.com");
    const idn = try expectCheck("https://xn--bcher-kva.example/", "", .warn, .idn, "xn--bcher-kva.example");
    try std.testing.expectEqualStrings("bücher.example", std.mem.sliceTo(&idn.unicode, 0));
    const raw = try expectCheck("https://bücher.example/", "", .warn, .idn, "bücher.example");
    try std.testing.expectEqualStrings("bücher.example", std.mem.sliceTo(&raw.unicode, 0));
    try std.testing.expectEqualStrings("", std.mem.sliceTo(&check("https://example.com/", "").unicode, 0));
}

test "a host that reads like a trusted domain is warned about" {
    const trusted = "github.com\nmicrosoft.com\nx.com";
    // gіthub.com, with a Cyrillic і, and ģithub.com.
    const cyrillic = try expectCheck("https://xn--gthub-n2e.com/", trusted, .warn, .look_alike, "xn--gthub-n2e.com");
    try std.testing.expectEqualStrings("github.com", std.mem.sliceTo(&cyrillic.trusted, 0));
    try std.testing.expectEqualStrings("gіthub.com", std.mem.sliceTo(&cyrillic.unicode, 0));
    _ = try expectCheck("https://xn--ithub-71a.com/", trusted, .warn, .look_alike, "xn--ithub-71a.com");
    _ = try expectCheck("https://login.gihtub.com/", trusted, .warn, .look_alike, "login.gihtub.com");
    _ = try expectCheck("https://githuh.com/", trusted, .warn, .look_alike, "githuh.com");
    _ = try expectCheck("https://rnicrosoft.com/", trusted, .warn, .look_alike, "rnicrosoft.com");
    _ = try expectCheck("https://g1thub.com/", trusted, .warn, .look_alike, "g1thub.com");
    // A short domain is matched only letter for letter, and different names are not alike.
    _ = try expectCheck("https://y.com/", trusted, .ask, .none, "y.com");
    _ = try expectCheck("https://gitlab.com/", trusted, .ask, .none, "gitlab.com");
    _ = try expectCheck("https://github.io/", trusted, .ask, .none, "github.io");
}

test "Punycode decodes as RFC 3492 does" {
    var points: [host_capacity]u21 = undefined;
    const munich = try decode("mnchen-3ya", &points);
    var text: [unicode_capacity]u8 = undefined;
    var len: usize = 0;
    for (munich) |point| len += try std.unicode.utf8Encode(point, text[len..]);
    try std.testing.expectEqualStrings("münchen", text[0..len]);
    try std.testing.expectError(error.Malformed, decode("99999999999", &points));
}
