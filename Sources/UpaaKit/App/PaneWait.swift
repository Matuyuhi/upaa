import Foundation

/// What upaa wait waits for (#405): the end of what a pane does. The pane is looked at again and again, until it has ended
/// and stayed so for a moment, since a shell just given a command, or a Claude Code a message, may not have started on it
/// yet.
final class PaneWait {
    /// How often to look at the pane.
    static let interval: TimeInterval = 0.2
    /// How long the shell has to stay at its prompt, and a Claude Code at the end of its turn, whose status file is read only
    /// every few seconds.
    static let promptSettles: TimeInterval = 0.5
    static let claudeSettles = TabbedWindow.readInterval + 1

    private var ended: (word: String, at: Date)?

    /// How the pane ended, for the command to print, or nil while it goes on: done with its shell at the prompt, or with a
    /// Claude Code in it idle or asking (ClaudeState). command, how the shell's last one ended, takes the place of done:
    /// nil when that is not asked for or not known.
    func look(claude: ClaudeStatus?, atPrompt: Bool, command: CommandEnd?, now: Date) -> String? {
        let word: String?
        if let claude {
            word = claude == .working ? nil : ClaudeState(claude).rawValue
        } else {
            word = atPrompt ? command?.result ?? "done" : nil
        }
        if word != ended?.word { ended = word.map { ($0, now) } }
        guard let ended, now.timeIntervalSince(ended.at) >= (claude == nil ? Self.promptSettles : Self.claudeSettles)
        else { return nil }
        return ended.word
    }
}
