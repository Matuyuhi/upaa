/// What a pane's Claude Code is doing, in the words of upaa list's last column.
enum ClaudeState: String {
    case idle, working, asking

    init(_ status: ClaudeStatus) {
        switch status {
        case .idle: self = .idle
        case .working: self = .working
        case .asking: self = .asking
        }
    }
}
