import Foundation

/// The parts of a text that look like keys, tokens or passwords, so that a list does not show one pasted into a
/// conversation. Not every one can be told from other words.
enum HiddenKeys {
    /// Each finds one, as its first group or, without one, as a whole.
    private static let kinds = [
        // What is given to a name for one: API_KEY=…, "token": "…".
        #"(?i)(?:[_-]key|apikey|secret|token|password|passwd|pwd|パスワード)["'”」]?\s*[:=：＝]\s*["'“「]?([^\s"'”」、。,;]{6,})"#,
        // What a request to a server signs in with, and the password in an address.
        #"(?i)\b(?:bearer|basic)\s+([^\s"']{8,})"#,
        #"://[^\s/:@]+:([^\s/@]+)@"#,
        // AWS's key IDs, whose rest can be all letters, and its secrets, which can have slashes.
        #"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"#,
        #"(?<![A-Za-z0-9/+=])(?=[A-Za-z0-9/+]*[0-9])(?=[A-Za-z0-9/+]*[a-z])(?=[A-Za-z0-9/+]*[A-Z])[A-Za-z0-9/+]{40}(?![A-Za-z0-9/+=])"#,
        // A private key, up to its end or the text's, and a line of one, or of a certificate.
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----\s*(.+?)\s*(?:-----END|\z)"#,
        #"[A-Za-z0-9/+]{60,}={0,2}"#,
        // Any other: a long run of letters and digits, with what is joined to it (sk-ant-api03-…, ghp_…, eyJ….eyJ….…).
        #"[A-Za-z0-9_+~.-]*(?<![A-Za-z0-9+])(?=[A-Za-z+]*[0-9])(?=[0-9+]*[A-Za-z])[A-Za-z0-9+]{20,}[A-Za-z0-9_+=~.-]*"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    /// By where they start, none overlapping another.
    static func ranges(in text: String) -> [Range<String.Index>] {
        let found = kinds.flatMap { kind in
            kind.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range(at: kind.numberOfCaptureGroups), in: text)
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { ranges, next in
            if let last = ranges.last, next.lowerBound < last.upperBound {
                ranges[ranges.count - 1] = last.lowerBound ..< max(last.upperBound, next.upperBound)
            } else {
                ranges.append(next)
            }
        }
    }
}
