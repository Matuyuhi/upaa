import Foundation

/// Writes the open tabs' screens to the disk while upaa runs, so that the launch after a crash has them too (#511), in the
/// files the tabs get when they close or upaa quits (ClosedTabs), which are not written after a crash.
final class OpenScreens {
    /// How often, so at most this much of what was printed is missing after a crash.
    static let interval: TimeInterval = 30
    /// How old the file of a tab in which nothing changes gets before it is written again: the retention counts from its
    /// date, which stands for when upaa ended.
    static let oldest: TimeInterval = 60 * 60

    /// What makes a tab's file another one: what its panes show (TerminalSession.changes), their folders, colors and places,
    /// and which has the keyboard.
    private struct Content: Equatable {
        let changes: [UInt64]
        let panes: [[String: String]]
        let focused: Int
    }

    private let closed: ClosedTabs
    /// What the file of each tab has, and when it was written.
    private var written: [UUID: (content: Content, at: Date)] = [:]

    init(in closed: ClosedTabs) {
        self.closed = closed
    }

    /// Writes those that changed since they were last written. tabs are all that are open.
    func write(_ tabs: [OpenTab], now: Date) {
        let open = Set(tabs.map(\.id))
        closed.follow(open: open)
        written = written.filter { open.contains($0.key) }
        for tab in tabs {
            // What is typed for a password does not show, but the screen is left alone until the program has it.
            guard !tab.sessions.contains(where: \.hidesInput) else { continue }
            // Taken before the screens are read, so that what is printed meanwhile counts as new the next time.
            let content = Content(changes: tab.sessions.map(\.changes), panes: tab.panes.map(\.entries), focused: tab.pane.index)
            if let last = written[tab.id], last.content == content, now.timeIntervalSince(last.at) < Self.oldest,
               closed.hasFile(tab.id) { continue }
            // Not when it fails, so that it is tried again the next time.
            closed.write(tab, now: now) { [weak self] in self?.written[tab.id] = (content, now) }
        }
    }
}
