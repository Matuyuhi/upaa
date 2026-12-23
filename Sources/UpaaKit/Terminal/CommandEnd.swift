import Foundation

/// How a command typed at the shell's prompt ended, as upaa's zsh and fish startup files report it
/// (core/src/term/ShellCommand.zig), and the words that say it.
struct CommandEnd: Equatable {
    /// The program's name, as it was typed.
    let name: String
    /// Its exit code: 0 when it succeeded.
    let code: Int
    /// How long it ran.
    let ran: TimeInterval

    /// Only a command that ran for longer than this is said to have ended.
    static let long: TimeInterval = 10

    /// typed is the command line, or its start.
    init(typed: String, code: Int, ran: TimeInterval) {
        name = Self.name(in: typed)
        self.code = code
        self.ran = ran
    }

    var succeeded: Bool { code == 0 }

    /// Whether its tab says it: not for a short one, not while the user looks at the tab, and not beside a Claude Code,
    /// whose own state the tab shows (ClaudeStatus.isNews).
    func isNews(claude: ClaudeStatus?, isLookedAt: Bool) -> Bool {
        ran > Self.long && claude == nil && !isLookedAt
    }

    /// What upaa wait --result prints.
    var result: String { succeeded ? "succeeded" : "failed \(code)" }

    /// What the tab says: "zig failed (1) · 48s".
    var line: String {
        succeeded ? String(localized: "\(name) succeeded · \(time)") : String(localized: "\(name) failed (\(code)) · \(time)")
    }

    /// What macOS's notification says.
    var notice: String {
        succeeded ? String(localized: "\(name) succeeded after \(time)") : String(localized: "\(name) failed (\(code)) after \(time)")
    }

    private var time: String { Self.duration.string(from: ran.rounded(.down)) ?? "" }

    private static let duration: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 2
        return formatter
    }()

    /// The first program of a command line, without its folder: gradlew in "cd app && ./gradlew build". Variables set
    /// for it (CI=1 make), a cd before it, and sudo and time without options are passed over. What would change the
    /// direction of the words beside it is taken out, as from a title.
    private static func name(in typed: String) -> String {
        let skipped = #/\s*(?:\w+=(?:"[^"]*"|'[^']*'|[^\s"'])*\s+|cd\s[^&;|]*(?:&&|;)\s*|(?:sudo|time)\s+(?=[^\s\-;&|]))*/#
        let rest = typed.trimmingPrefix(skipped)
        let word = rest.prefix { !$0.isWhitespace && !";&|".contains($0) }
        var name = word.split(separator: "/").last.map(String.init) ?? String(word)
        name.unicodeScalars.removeAll(where: \.properties.isBidiControl)
        return name
    }
}
