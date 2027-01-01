import Foundation

/// What a pane printed as it goes into the input of a Claude Code (#702): a command's output under a heading that says which
/// command it was, or the selected text alone.
struct TextForClaude {
    /// The command line that printed it, and its exit code, nil while it still runs; nil for a selection.
    let command: (line: String, code: Int?)?
    let lines: TypedLines
    /// Whether the terminal no longer has its start.
    let lostStart: Bool
    /// The characters of a command line that a menu shows.
    private static let menuLength = 60

    /// nil for an output of blank lines.
    init?(output: String, of line: String, code: Int?, lostStart: Bool = false) {
        self.init(output, command: (line, code), lostStart: lostStart)
    }

    init?(selection: String) {
        self.init(selection, command: nil, lostStart: false)
    }

    private init?(_ text: String, command: (line: String, code: Int?)?, lostStart: Bool) {
        lines = TypedLines(endOf: text)
        guard !lines.shown.isEmpty else { return nil }
        self.command = command
        self.lostStart = lostStart
    }

    /// How many lines it has, also those that do not go.
    var count: Int { lines.linesBefore + lines.shown.count }
    /// Whether only its end goes.
    var isCut: Bool { lostStart || lines.linesBefore > 0 || lines.charactersBefore > 0 }

    /// "8 lines", in the user's language.
    var size: String {
        lostStart ? String(localized: "Lines: \(count) or more") : String(localized: "Lines: \(count)")
    }

    /// The command line and its exit code, or that it still runs, with what would not be seen written out; nil for a selection.
    var heading: String? {
        command.map { TypedText.visible("`\($0.line)` (\($0.code.map { "exit \($0)" } ?? "still running"))") }
    }

    /// The command line for a menu, with … after the start of a long one; nil for a selection.
    var shortCommand: String? {
        command.map { TypedText.visible(String($0.line.prefix(Self.menuLength))) + ($0.line.count > Self.menuLength ? "…" : "") }
    }

    /// How much of the output its end is, as upaa read --last prints it; nil for a whole one. In English for a user of any
    /// language, as what upaa wait prints.
    var share: String? {
        guard isCut else { return nil }
        if lines.charactersBefore > 0, let shown = lines.charactersShown { return "last \(shown) characters" }
        return "last \(lines.shown.count) of \(lostStart ? "more than " : "")\(count) lines"
    }

    /// What is pasted, one after the other. Claude Code shows a paste of several lines only as "[Pasted text #1 +8 lines]", and
    /// what comes before and after it as it is (tried with Claude Code 2.1.358). So the heading goes in a paste of its own and
    /// says what the lines are, with the whole command line, as nothing goes further before the user reads it and presses
    /// Return. What would not be seen is written out, and no @ in it names a file for Claude Code to read.
    var pastes: [String] {
        let body = lines.shown.map { LineMention.namingNoFile($0.text) }.joined(separator: "\n")
        if let heading { return [LineMention.namingNoFile(heading) + ": ", body + "\n"] }
        // The space, since a / or ! at the start of its input is a command to Claude Code.
        return [" " + body + (lines.shown.count > 1 ? "\n" : " ")]
    }
}
