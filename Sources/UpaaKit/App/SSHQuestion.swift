import Foundation

/// A question of ssh's, read from the words it asks with, for the box over its pane (QuestionBox, #540).
struct SSHQuestion {
    enum Kind: Equatable {
        /// For a passphrase or a password, named by placeholder.
        case secret(placeholder: String)
        /// Answered with yes, by a button with this title, or not at all.
        case confirm(button: String)
        /// Only tells the user something, such as to touch a security key, until ssh takes it back.
        case notice
    }

    /// The answer to a question of the kind confirm.
    static let yes = "yes"

    let kind: Kind
    let title: String
    /// More for the user to see before the answer.
    let lines: [String]

    private static let keyPassphrase = expression("^Enter passphrase for key '(.+)': *$")
    private static let password = expression("^(.+)'s password: *$")
    private static let unknownHost = expression(#"^The authenticity of host '([^' ]+)(?: \(.*\))?' can't be established\.?$"#)
    private static let fingerprint = expression(#"^(\S+) key fingerprint is:? (\S+?)\.?$"#)
    /// The lines about an unknown host that say no more than the box itself.
    private static let plainLines = expression(
        #"^(This key is not known by any other names\.?|Are you sure you want to continue connecting \(yes/no.*)$"#)

    /// words are what ssh asks with, and hint its kind (SSH_ASKPASS_PROMPT), "" for a password. Words in another form than
    /// ssh's own today show as they are.
    init(_ words: String, hint: String) {
        let written = words.split(whereSeparator: \.isNewline).map { TypedText.visible($0.trimmingCharacters(in: .whitespaces)) }
        let first = written.first ?? ""
        if hint == "none" {
            (kind, title, lines) = (.notice, first, Array(written.dropFirst()))
        } else if hint == "confirm" {
            (kind, title, lines) = (.confirm(button: String(localized: "Allow")), first, Array(written.dropFirst()))
        } else if let host = Self.match(Self.unknownHost, first)?.first {
            kind = .confirm(button: String(localized: "Connect"))
            title = String(localized: "First connection to \(host)")
            lines = written.dropFirst().filter { Self.match(Self.plainLines, $0) == nil }.flatMap { line in
                Self.match(Self.fingerprint, line).map { [String(localized: "\($0[0]) fingerprint"), $0[1]] } ?? [line]
            }
        } else if words.contains("(yes/no") {
            (kind, title, lines) = (.confirm(button: String(localized: "Connect")), first, Array(written.dropFirst()))
        } else if written.count == 1, let key = Self.match(Self.keyPassphrase, first)?.first {
            kind = .secret(placeholder: String(localized: "Passphrase"))
            title = String(localized: "Key passphrase: \(Chrome.place(key))")
            lines = []
        } else if written.count == 1, let account = Self.match(Self.password, first)?.first {
            kind = .secret(placeholder: String(localized: "Password"))
            title = String(localized: "Password: \(account)")
            lines = []
        } else {
            (kind, title, lines) = (.secret(placeholder: String(localized: "Answer")), first, Array(written.dropFirst()))
        }
    }

    private static func expression(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    /// What the pattern's groups matched in the text, or nil when it does not match.
    private static func match(_ expression: NSRegularExpression, _ text: String) -> [String]? {
        guard let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}
