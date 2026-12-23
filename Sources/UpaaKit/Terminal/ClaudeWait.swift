import Foundation

/// A Claude Code that waits for the user: since when, what for, and its one line about it ("" without one).
struct ClaudeWait {
    let since: Date
    let need: ClaudeReport.Need
    let message: String

    /// nil unless status, what the pane's Claude Code is doing, is that it asks. said is what it says of it, if it says,
    /// and last the wait as of the last look, which goes on. With another line it asks something else, so the user has
    /// answered in between, and it waits from now: its work between two questions can be too short for a look to see.
    init?(_ status: ClaudeStatus?, said: ClaudeReport?, after last: ClaudeWait?, now: Date) {
        guard status == .asking else { return nil }
        need = said?.need ?? .unsaid
        message = said?.message ?? ""
        if let last, last.message == message || last.message.isEmpty || message.isEmpty {
            since = last.since
        } else {
            since = now
        }
    }
}
