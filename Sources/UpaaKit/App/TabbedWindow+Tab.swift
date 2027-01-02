import AppKit

/// A tab of a window, and what is known of the programs in its panes.
extension TabbedWindow {
    final class Tab {
        /// The terminal, or the split view that holds the tab's panes.
        var top: NSView
        /// The pane that has (or last had) the keyboard.
        var focus: TerminalView
        /// A pane wrote to its screen while another tab was shown, or its Claude Code's turn ended or it started to ask
        /// while the tab was not being looked at (isLookedAt), and the tab has not been seen since.
        var unseen: Unseen?
        /// A pane rang the bell while the tab was not being looked at (another tab was shown, or upaa was not the
        /// active app), and the tab has not been seen since (#270).
        var bell = false
        /// The newest notification a program in the tab sent while the tab was not being looked at, until it is seen
        /// with its bell (#314).
        var notice: String?
        /// How the last long command that ended while the tab was not being looked at did, and its pane, until the tab is
        /// seen with its bell or that pane runs another.
        var ended: (pane: ObjectIdentifier, command: CommandEnd)?
        /// The question about a program's clipboard read, asked from one of its panes, shows on the window (#356).
        var asksClipboard = false
        /// Whether the tab has the bell's mark and counts in the Dock.
        var rings: Bool { bell || asksClipboard }
        /// How far along a program in the tab says it is: the focused pane's, or else the first pane's that says (#314).
        var progress: TerminalSession.Progress? {
            focus.session.progress ?? panes.lazy.compactMap(\.session.progress).first
        }
        /// What the Claude Code in each of its panes is doing and where it works; read with the directories and programs.
        var claudes: [ObjectIdentifier: ClaudeCode] = [:]
        /// What the Claude Code in each of its panes says it is doing (OSC 7501, #350), as soon as it says, also on the
        /// far side of ssh, where there is no status file to read.
        var said: [ObjectIdentifier: ClaudeReport] = [:]
        /// The Claude Codes in its panes that wait for the user, as of the last refresh.
        var waits: [ObjectIdentifier: ClaudeWait] = [:]
        /// What a pane's Claude Code is doing: what it says, or else what its status file says; nil without one.
        func status(of pane: TerminalView) -> ClaudeStatus? {
            let id = ObjectIdentifier(pane)
            return said[id]?.current ?? claudes[id]?.status
        }
        /// What the tab's Claude Code that asks said about it: the focused pane's, or else the first pane's; nil when
        /// none said, as one known only from its status file.
        var asking: ClaudeReport? {
            ([focus] + panes).lazy.compactMap(self.report(of:)).first { $0.status == .asking }
        }
        /// What a pane's Claude Code said, or, while an ssh that it runs asks (#540), the question.
        func report(of pane: TerminalView) -> ClaudeReport? {
            pane.questions.current.map { ClaudeReport(question: $0.title) } ?? said[ObjectIdentifier(pane)]
        }
        /// What a pane's Claude Code is doing, where an ssh that it runs and that asks counts as it asking.
        func state(of pane: TerminalView) -> ClaudeStatus? { pane.questions.current == nil ? status(of: pane) : .asking }
        /// The Claude Code that needs the user most, nil without one.
        var claude: ClaudeStatus? { panes.compactMap(state(of:)).max() }
        /// The Claude Code in a pane, not one on the far side of ssh. It is read every few seconds, so one that has since
        /// quit no longer counts.
        func running(in pane: TerminalView) -> ClaudeCode? {
            claudes[ObjectIdentifier(pane)].flatMap { $0.pid == pane.session.foreground ? $0 : nil }
        }
        /// A pane's directory: where its Claude Code works (a worktree, or a folder it moved to), else the shell's. The
        /// changes, the branch, the place shown, and new tabs and panes follow it.
        func directory(of pane: TerminalView) -> String? {
            running(in: pane)?.directory ?? pane.session.cwd
        }
        /// The pane whose Claude Code gets the lines of the changes (#491): the focused one, or else the first with one.
        var asked: TerminalView? { ([focus] + panes).first { running(in: $0) != nil } }
        /// Where its panes are, the first's before the others': the folder of its shell, which stays when the Claude Code
        /// in it goes to another one, then that Claude Code's.
        var folders: [String] { panes.flatMap { [$0.session.cwd, directory(of: $0)] }.compactMap { $0 } }
        /// Whether the upaa command may read, type into and close its panes, and run a command in a new pane when called
        /// from one of them; set in the tab's menu.
        var access = RemoteAccess.ask
        /// The name's color and the background's, set in the tab's menu or with the upaa command (#302).
        var colors = TabColors()
        /// While the focused pane fills the tab (Shift-Cmd-Return), what holds its place among the other panes.
        var zoom: ZoomSlot?
        /// The panes folded into their chips in the footer (#815), the last one folded last. One is always open, and focus is.
        var folded: [TerminalView] = []
        /// Those whose last command ended since they were folded, until the next one starts.
        var endedFolded: Set<ObjectIdentifier> = []
        /// What is in the pane's place among the others: the pane, or what holds it while it is zoomed.
        func place(of pane: TerminalView) -> NSView { zoom.flatMap { $0.pane === pane ? $0 : nil } ?? pane }
        /// The Claude Code session from last time that each of its panes opens again, and its folder, until its turn
        /// comes (#382), the panes' shells started.
        var resuming: [ObjectIdentifier: (session: String, cwd: String)] = [:]
        /// The Claude Code session of a pane: the one waiting for its turn, or else the one running, as last read.
        func session(in pane: TerminalView) -> String? {
            resuming[ObjectIdentifier(pane)]?.session ?? running(in: pane)?.session
        }
        /// The repository it is grouped under, nil outside one, and the one the focused pane is in with its branch, both
        /// as last read (TabbedWindow.group).
        var project: Project?
        var checkout: GitCheckout?
        /// The focused pane's folder while that pane waits for its turn: the tab shows faded. Its turn comes before the
        /// others' in the tab.
        var opening: String? { resuming[ObjectIdentifier(focus)]?.cwd }
        /// Names the tab in the panes kept for the next launch (LastPane.tab) and among the closed tabs.
        let id = UUID()

        init(_ terminal: TerminalView) {
            top = terminal
            focus = terminal
        }

        /// Panes from left to right, top to bottom, also the folded ones.
        var panes: [TerminalView] { top.terminals }
        /// Those that are not folded.
        var open: [TerminalView] { panes.filter { !isFolded($0) } }
        /// Whether the pane, or every pane in the split, is folded.
        func isFolded(_ view: NSView) -> Bool { view.isFolded(among: folded) }
        /// The split that the view is a part of, folded or not; nil for the top one and a tab's only pane.
        func split(with view: NSView) -> PaneSplit? { (top as? PaneSplit)?.split(with: view) }
        /// Where each pane is with none folded or zoomed, in the tab's view, where up is larger.
        var places: [(pane: TerminalView, frame: NSRect)] {
            (top as? PaneSplit)?.places(in: top.bounds) ?? [(focus, top.bounds)]
        }
        func frame(of pane: TerminalView) -> NSRect { places.first { $0.pane === pane }?.frame ?? top.bounds }
    }
}
