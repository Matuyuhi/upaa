import Foundation

/// Writes the open tabs' screens to the disk while upaa runs, so that the launch after a crash has them too (#511), in the
/// files the tabs get when they close or upaa quits (ClosedTabs), which are not written after a crash.
@MainActor
final class OpenScreens {
    /// How often, so at most this much of what was printed is missing after a crash.
    static let interval: TimeInterval = 30
    /// How old the file of a tab in which nothing changes gets before it is written again: the retention counts from its
    /// date, which stands for when upaa ended.
    static let oldest: TimeInterval = 60 * 60

    private let closed: ClosedTabs
    /// What each tab's screens were when they were last written (TerminalSession.changes), and when that was.
    private var written: [UUID: (changes: [UInt64], at: Date)] = [:]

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
            let changes = tab.sessions.map(\.changes)
            if let last = written[tab.id], last.changes == changes, now.timeIntervalSince(last.at) < Self.oldest,
               closed.hasFile(tab.id) { continue }
            written[tab.id] = (changes, now)
            closed.write(tab, now: now)
        }
    }
}
