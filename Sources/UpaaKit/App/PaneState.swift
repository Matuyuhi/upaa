/// What goes on in a folded pane, as the mark on its chip shows it (PaneChipMark).
enum PaneState: Equatable {
    /// Nothing runs, and how the last command ended is not known.
    case idle
    case running
    /// Its Claude Code, or an ssh that it runs, waits for the user.
    case asking(ClaudeReport.Need?)
    case succeeded
    case failed(code: Int)

    /// claude is what its Claude Code does, nil without one, and need what that waits for, when it said. last is how its last command ended, which only zsh and fish say.
    init(claude: ClaudeStatus?, need: ClaudeReport.Need?, isRunning: Bool, last: CommandEnd?) {
        switch claude {
        case .asking?: self = .asking(need)
        case .working?: self = .running
        case .idle?: self = .idle
        case nil where isRunning: self = .running
        case nil: self = last.map { $0.succeeded ? .succeeded : .failed(code: $0.code) } ?? .idle
        }
    }

    /// The same in words, nil with nothing to say.
    var words: String? {
        switch self {
        case .idle: nil
        case .running: String(localized: "still running")
        case .asking(let need): TabbedWindow.asking(need)
        case .succeeded: String(localized: "succeeded")
        case .failed(let code): String(localized: "failed (\(code))")
        }
    }
}
