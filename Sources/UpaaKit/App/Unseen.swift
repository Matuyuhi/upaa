import Foundation

/// Why a tab has the dot (#169): what happened in it while another tab was shown, or, of its Claude Code, while
/// the user did not look at it (#514), until the user does.
enum Unseen {
    /// A pane wrote to its screen, or its Claude Code started to ask. While that one asks, the dot says so instead.
    case output
    /// A Claude Code ended its turn. It stays the reason when that Claude Code asks, works or is gone after it (#410).
    case finished

    /// With news of a Claude Code (ClaudeStatus.isNews), after what the tab had the dot for before.
    init(after last: Unseen?, claude: ClaudeStatus) {
        self = last == .finished || claude == .idle ? .finished : .output
    }

    /// What is left of it once a Claude Code shows up in the tab, also one heard again after a silence (#410): the output
    /// from before does not count.
    var afterClaudeStarts: Unseen? { self == .output ? nil : self }

    /// What the dot says to VoiceOver.
    var words: String {
        switch self {
        case .output: String(localized: "New output")
        case .finished: String(localized: "Claude finished")
        }
    }
}
