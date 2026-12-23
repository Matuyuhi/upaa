import Foundation

/// An open tab as it is kept, when it closes and while it is open (ClosedTabs).
struct OpenTab {
    let id: UUID
    let title: String
    /// Those whose shells still run, and the one that gets the keyboard when the tab opens again.
    let panes: [LastPane]
    let pane: LastPane
    /// All the tab's panes', in their order.
    let sessions: [TerminalSession]

    /// What each pane shows, with the scrollback above it.
    func screens() -> [[UInt8]] { sessions.map { $0.history() } }
}
