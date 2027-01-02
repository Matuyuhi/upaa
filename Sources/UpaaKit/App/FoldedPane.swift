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

    init(_ pane: TerminalView, in tab: TabbedWindow.Tab) {
        let session = pane.session, running = session.running, last = session.lastCommand
        id = ObjectIdentifier(pane)
        // An ssh may ask in a pane without one.
        if tab.status(of: pane) != nil {
            name = Self.name(ofClaude: session.title)
        } else {
            // The whole line is only known with what it printed.
            let line = (session.output ?? session.outputSoFar).map(session.command(of:)) ?? running ?? last?.name ?? ""
            name = line.isEmpty ? Footer.shell : TypedText.visible(String(line.prefix(Self.nameLength)))
        }
        let claude = tab.state(of: pane)
        state = PaneState(claude: claude, need: tab.report(of: pane)?.need, isRunning: running != nil, last: last)
        isNews = tab.endedFolded.contains(id) && claude == nil && running == nil && last != nil
        frame = tab.frame(of: pane)
        self.tab = tab.places.map { $0.frame }
    }

    /// A Claude Code's title without the mark that it starts with, which changes all the time while it works. The chip has its
    /// own (PaneState).
    static func name(ofClaude title: String?) -> String {
        title.map { String($0.trimmingPrefix(#/[^\p{L}\p{N}]\s+/#)) } ?? "Claude Code"
    }
}
