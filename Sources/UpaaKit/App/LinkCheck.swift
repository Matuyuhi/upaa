import CUpaaCore
import Foundation

/// What core/src/link/Check.zig found in a link before it opens (#254).
struct LinkCheck {
    enum Verdict { case open, ask, warn, refuse }

    let verdict: Verdict
    /// UPAA_LINK_REASON_*: why a link is warned about or refused.
    let reason: Int
    let plainHTTP: Bool
    let ipAddress: Bool
    /// The host trust is kept for (lowercase, no www. in front), which the links panel groups by.
    let host: String
    /// The host's Unicode form for an international domain name, else empty.
    let unicode: String
    /// The trusted domain that covers the host (open), or that the host looks like (a look-alike).
    let trusted: String

    init(_ address: String, handle: OpaquePointer) {
        var result = UpaaLinkCheck()
        let bytes = Array(address.utf8)
        upaa_link_check(handle, bytes, bytes.count, &result)
        let verdicts: [Int: Verdict] = [Int(UPAA_LINK_OPEN): .open, Int(UPAA_LINK_ASK): .ask, Int(UPAA_LINK_WARN): .warn]
        verdict = verdicts[Int(result.verdict)] ?? .refuse
        reason = Int(result.reason)
        plainHTTP = result.plain_http
        ipAddress = result.ip_address
        host = Self.text(result.host)
        unicode = Self.text(result.unicode)
        trusted = Self.text(result.trusted)
    }

    /// A NUL-terminated C array as text.
    private static func text<T>(_ array: T) -> String {
        withUnsafeBytes(of: array) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Why the link is warned about or refused, in a line.
    var problem: String {
        switch reason {
        case Int(UPAA_LINK_REASON_SCHEME): return String(localized: "Only web pages (http and https) open from upaa.")
        case Int(UPAA_LINK_REASON_USERINFO):
            return String(localized: "The part before @ reads like a site, but the link goes to \(host).")
        case Int(UPAA_LINK_REASON_LOOK_ALIKE):
            return unicode.isEmpty
                ? String(localized: "It is a different domain made to look like \(trusted).")
                : String(localized: "It is a different domain (an international domain name) made to look like \(trusted).")
        case Int(UPAA_LINK_REASON_IDN):
            return String(localized: "It is an international domain name, whose letters can pass for others.")
        default: return String(localized: "This is not a web address.")
        }
    }

    /// A note on the link that does not stop it, for the trust question.
    var notes: [String] {
        (ipAddress ? [String(localized: "The address is an IP address, not a domain name.")] : [])
            + (plainHTTP ? [String(localized: "The connection is not encrypted (http).")] : [])
    }
}
