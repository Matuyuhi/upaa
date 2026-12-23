//! What may open of the links a program prints (link/Check.zig).
const std = @import("std");
const Check = @import("core").Check;
const host_capacity = Check.host_capacity;
const unicode_capacity = Check.unicode_capacity;
const Verdict = Check.Verdict;
const Reason = Check.Reason;
const Result = Check.Result;
const run = Check.run;
const decode = Check.decode;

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

test "a backslash before the path is refused, and one after it is not" {
    const trusted = "example.com\nexample.org";
    for ([_]struct { []const u8, Check.Verdict, []const u8 }{
        .{ "https://example.com\\@example.org/", .refuse, "" },
        .{ "https://example.com\\", .refuse, "" },
        .{ "https://example.com/a\\b", .open, "example.com" },
        .{ "https://example.com?a\\b#c\\d", .open, "example.com" },
    }) |case| {
        const address, const verdict, const host = case;
        var result: Check.Result = undefined;
        Check.run(address, trusted, &result);
        try std.testing.expectEqual(verdict, result.verdict);
        try std.testing.expectEqualStrings(host, std.mem.sliceTo(&result.host, 0));
    }
}
