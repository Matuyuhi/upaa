import Foundation

/// What upaa read --last gives (#728): what the last command that ended in a pane printed, also what has scrolled out of view.
/// Taken once, before the question about it, so that what goes is what the user allowed, whatever the pane prints meanwhile.
struct LastOutput {
    private let text: TextForClaude
    private let isInView: Bool

    /// nil without one, for the reason that problem says.
    init?(of pane: TerminalView) {
        guard let last = pane.output.last else { return nil }
        text = last.text
        isInView = pane.output.isInView(last.output)
    }

    static func problem(in pane: TerminalView) -> String {
        if !pane.session.isAtPrompt { return String(localized: "The pane is still busy.") }
        if pane.session.lastCommand == nil {
            return String(localized: "The pane's shell does not say what a command printed. zsh and fish do.")
        }
        return String(localized: "The pane's last command printed nothing, or it was cleared from the screen.")
    }

    /// The command's line and exit code, as over what goes to a Claude Code (#702), then the lines.
    var printed: String { ([text.heading].compactMap { $0 } + text.lines.shown.map(\.text)).joined(separator: "\n") + "\n" }

    /// For the question: the command's line, and how much goes.
    var detail: String {
        var size = [text.size + "."]
        if text.isCut { size.append(String(localized: "Only its end is read (lines: \(text.lines.shown.count)).")) }
        if !isInView { size.append(String(localized: "That includes what is out of view.")) }
        return [text.heading, size.joined(separator: " ")].compactMap { $0 }.joined(separator: "\n")
    }
}
