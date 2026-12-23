import Foundation

extension ClosedTabs {
    struct Tab: Codable {
        /// The tab's own (LastPane.tab).
        let id: UUID
        /// As the tab list named it.
        let title: String
        /// The directory of the pane that gets the keyboard when it opens again (pane).
        let cwd: String
        let closed: Date
        /// Where it opens again in the window's order: where it was in its window, or 0 for a tab of a closed window
        /// (#224).
        let index: Int
        /// The Claude Code session that ran in that pane, resumed when it opens again (#146).
        let claude: String?
        /// Its colors, which it takes again (#302); nil in a file from before them.
        let colors: TabColors?
        /// How many bytes each pane's screen takes, in the panes' order (LastPane.index), and which of them that pane is;
        /// nil in a file from before the others were kept.
        let lengths: [Int]?
        let pane: Int?
        /// The panes and their places in its splits (LastPane.entries); nil in a file from before they were kept, whose tab
        /// opens with that pane alone.
        let panes: [[String: String]]?
    }
}

extension ClosedTabs.Tab {
    /// A tab with a screen for each of its panes; pane is the one that gets the keyboard when it opens again.
    init(id: UUID, title: String, index: Int, closed: Date, screens: [[UInt8]], panes: [LastPane], pane: LastPane) {
        self.init(id: id, title: title, cwd: pane.cwd, closed: closed, index: index, claude: pane.session, colors: pane.colors,
                  lengths: screens.map(\.count), pane: pane.index, panes: panes.map(\.entries))
    }
}
