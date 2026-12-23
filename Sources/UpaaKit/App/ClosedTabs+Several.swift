import Foundation

/// What opening several closed tabs at once needs (File > Choose from Recent Tabs, #512).
extension ClosedTabs {
    /// The tabs that can open beside the open ones, newest first: without those with a Claude Code session that is running,
    /// and of those with the same session only the newest, since two tabs cannot go on with one conversation.
    func openable(running: Set<String>) -> [Tab] {
        var open = running
        return tabs.filter { tab in
            let sessions = tab.panesToOpen(with: []).compactMap(\.session)
            guard open.isDisjoint(with: sessions) else { return false }
            open.formUnion(sessions)
            return true
        }
    }

    /// The panes of the tabs with these ids, in the order the tabs had in their windows, each read only when it is asked for
    /// (TabbedWindow.reopenTabs). Those that are not there any more, or cannot open now, are left out.
    func read(_ ids: Set<UUID>, running: Set<String>) -> some Sequence<[LastPane]> {
        let chosen = Set(openable(running: running).map(\.id)).intersection(ids)
        return Self.inOrder(tabs).filter { chosen.contains($0.id) }.lazy.compactMap { [self] tab in
            read(tab.id).map { $0.tab.panesToOpen(with: $0.screens) }
        }
    }

    /// The tabs, given newest first, in the order they had in their window: each goes back to the place it was closed at,
    /// which moves those after it on, as when they open again one by one.
    static func inOrder(_ tabs: [Tab]) -> [Tab] {
        var placed: [(place: Int, tab: Tab)] = []
        for tab in tabs {
            // A damaged file can have any number.
            for index in placed.indices where placed[index].place >= tab.index { placed[index].place &+= 1 }
            placed.append((tab.index, tab))
        }
        return placed.sorted { $0.place < $1.place }.map(\.tab)
    }
}

extension ClosedTabs.Tab {
    /// Its panes as they open again, with their screens (ClosedTabs.read).
    func panesToOpen(with screens: [[UInt8]]) -> [LastPane] {
        var kept = (panes ?? []).compactMap(LastPane.init(entries:))
        if kept.isEmpty {
            kept = [LastPane(session: claude, cwd: cwd, colors: colors ?? TabColors(), window: 0, tab: id.uuidString,
                             index: pane ?? 0, places: [])]
        }
        return kept.map { one in
            var one = one.with(screens)
            one.focused = one.index == pane
            return one
        }
    }
}
