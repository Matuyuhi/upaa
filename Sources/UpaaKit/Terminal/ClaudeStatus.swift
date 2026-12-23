import Foundation

/// What a Claude Code running in a pane is doing (#72), from the status file it keeps per process in its config folder,
/// sessions/<pid>.json. The program name does not tell Claude Code apart: it runs as a file named after its version.
/// Ordered by how much it needs the user, so a tab with several takes the highest (max).
enum ClaudeStatus: Comparable {
    /// Its turn is over.
    case idle
    case working
    /// It asks for a permission or an answer.
    case asking

    /// The word for it that upaa list and upaa wait print, which 1.0 keeps.
    var word: String {
        switch self {
        case .idle: "idle"
        case .working: "working"
        case .asking: "asking"
        }
    }

    /// Whether a tab that is not looked at gets the dot for it: its turn is over or it asks, and was not before. last is what
    /// the pane's Claude Code said before, also when its silence since had it no longer shown (#410), and file what its
    /// status file said. One that just started has not ended a turn.
    func isNews(after last: ClaudeReport?, file: ClaudeStatus?) -> Bool {
        self != .working && self != last?.status ?? file ?? .idle
    }
}
