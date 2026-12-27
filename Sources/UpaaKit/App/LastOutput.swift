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

    /// Why the pane has none. A shell that has run nothing yet and one that does not report look the same.
    static func problem(in pane: TerminalView) -> String {
        pane.session.isAtPrompt
            ? String(localized: "The pane has no output of a command that has ended: none has run, it was stopped, it printed nothing, it was cleared from the screen, or the shell does not report it (zsh and fish do).")
            : String(localized: "The pane is still busy.")
    }

    /// The command's line and exit code, as over what goes to a Claude Code (#702), and how much this is of a longer output,
    /// then the lines.
    var printed: String {
        let first = [text.heading, text.share].compactMap { $0 }.joined(separator: ", ") + ":"
        return ([first] + text.lines.shown.map(\.text)).joined(separator: "\n") + "\n"
    }

    /// For the question: the command's line, and how much goes.
    var detail: String {
        var size = [text.size + "."]
        if text.isCut { size.append(String(localized: "Only its end is read (lines: \(text.lines.shown.count)).")) }
        if !isInView { size.append(String(localized: "That includes what is out of view.")) }
        return [text.heading.map { $0 + ":" }, size.joined(separator: " ")].compactMap { $0 }.joined(separator: "\n")
    }
}
