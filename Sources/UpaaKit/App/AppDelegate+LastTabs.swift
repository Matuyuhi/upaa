import AppKit

/// The tabs and Claude Code sessions of the last launch, kept for the next one.
extension AppDelegate {
    /// Rewritten as the panes are read, so that a crash leaves them too (keepPanes). Named after what was kept at first.
    private static let lastPanesKey = "claude-sessions"

    /// The most sessions not opened again that are kept from one launch to the next.
    private static let claudeSessionsLimit = 20

    /// The panes the last quit kept. Each session is typed into a shell when opened, which lets only a session ID's own shape
    /// through (ClaudeCode.command).
    static func loadPanes() -> [LastPane] {
        let saved = UserDefaults.standard.array(forKey: lastPanesKey) as? [[String: String]] ?? []
        return saved.compactMap(LastPane.init(entries:))
    }

    /// The sessions running in any window, or waiting for their turn to open again.
    private var runningSessions: Set<String> { Set(windows.flatMap { $0.lastPanes() }.compactMap(\.session)) }

    /// File > Open Past Claude Session, as a sheet on the key window (or the window of the sheet that is key), leaving out
    /// the sessions running in any window.
    @objc func showPastClaudeSessions(_ sender: Any?) {
        let key = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        guard let window = (key?.delegate as? TabbedWindow) ?? windows.first else { return NSSound.beep() }
        window.showPastClaudeSessions(running: runningSessions)
    }

    /// The toolbar's button for them, and File > Reopen Tabs from Last Time: they open in the key window, split as they
    /// were and with their screens, but for the sessions running again already; their Claude Codes start one at a time
    /// (TabbedWindow.reopenTabs).
    @objc func reopenLastTabs(_ sender: Any?) {
        guard let window = (NSApp.keyWindow?.delegate as? TabbedWindow) ?? windows.first else { return NSSound.beep() }
        let reopening = LastPane.left(of: lastPanes, running: runningSessions,
                                      exists: FileManager.default.fileExists(atPath:))
        lastPanes = []
        guard !reopening.isEmpty else { return NSSound.beep() }
        window.reopenTabs(reopening.map { panes in
            // Taken out of File > Recent Tabs with its screens, so that the tab does not open from there as well.
            guard let id = panes[0].tab.flatMap(UUID.init(uuidString:)), let screens = closedTabs.take(id)?.screens else { return panes }
            return panes.map { $0.with(screens) }
        })
    }

    /// Keeps the panes for the next launch, with those offered. It runs as the panes are read, when a window closes and at
    /// quit, so the next launch offers what was open last however upaa stopped.
    func keepPanes() {
        guard !quitting else { return }
        let kept = panesToKeep(in: windows).map(\.entries)
        guard UserDefaults.standard.array(forKey: Self.lastPanesKey) as? [[String: String]] != kept else { return }
        UserDefaults.standard.set(kept, forKey: Self.lastPanesKey)
    }

    /// What the next launch offers with these windows open. One with only its empty tab, as a launch opens it, has nothing
    /// to offer: kept, there would be one more at each launch.
    func panesToKeep(in windows: [TabbedWindow]) -> [LastPane] {
        let open = windows.filter { !$0.isBlank }.flatMap { $0.lastPanes() }
        return LastPane.kept(open: open, offered: LastPane.left(of: lastPanes, running: Set(open.compactMap(\.session))),
                             limit: Self.claudeSessionsLimit)
    }
}
