import AppIntents
import AppKit

/// A pane of upaa, named by its shell's process ID as the upaa command names it. A tab with one pane is one of these.
struct PaneEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tab"
    static var defaultQuery = PaneQuery()

    let id: Int
    @Property(title: "Name") var name: String
    @Property(title: "Folder") var folder: String
    @Property(title: "Claude Code") var claude: ClaudeState?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(folder)")
    }

    init(_ entry: TabbedWindow.PaneEntry) {
        id = Int(entry.pane.session.pid)
        folder = entry.directory ?? ""
        name = entry.pane.session.title ?? folder
        claude = entry.claude.map(ClaudeState.init)
    }

    /// The pane, while it is open.
    @MainActor
    var pane: (window: TabbedWindow, view: TerminalView)? {
        guard let app = NSApp.delegate as? AppDelegate else { return nil }
        for window in app.windows {
            if let entry = window.panes.first(where: { Int($0.pane.session.pid) == id }) { return (window, entry.pane) }
        }
        return nil
    }
}
