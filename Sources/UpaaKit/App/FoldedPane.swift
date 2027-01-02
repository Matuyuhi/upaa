import AppKit

/// What the chip of a folded pane says (PaneChip, #815).
struct FoldedPane: Equatable {
    let id: ObjectIdentifier
    /// The command that runs, or else ran last, or its Claude Code's title.
    let name: String
    let state: PaneState
    /// Its last command ended since it was folded, which the chip says in color and words.
    let isNews: Bool
    /// Where it was in its tab, and where all of the tab's panes were, for the map.
    let frame: NSRect
    let tab: [NSRect]
}

extension FoldedPane {
    /// The characters of a command line that are kept of it: more than a chip has room for.
    private static let nameLength = 60

    /// claude is what the Claude Code in the pane does, nil without one.
    init(_ pane: TerminalView, claude: ClaudeStatus?, hasEnded: Bool, frame: NSRect, tab: [NSRect]) {
        let session = pane.session, running = session.running, last = session.lastCommand
        id = ObjectIdentifier(pane)
        if claude != nil {
            name = session.title ?? "Claude Code"
        } else {
            // The whole line is only known with what it printed.
            let line = (session.output ?? session.outputSoFar).map(session.command(of:)) ?? running ?? last?.name ?? ""
            name = line.isEmpty ? Footer.shell : TypedText.visible(String(line.prefix(Self.nameLength)))
        }
        state = PaneState(claude: claude, isRunning: running != nil, last: last)
        isNews = hasEnded && claude == nil && running == nil && last != nil
        self.frame = frame
        self.tab = tab
    }
}
