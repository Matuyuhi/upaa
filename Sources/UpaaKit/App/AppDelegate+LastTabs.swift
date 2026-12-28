import AppKit

/// The tabs and Claude Code sessions of the last launch, kept for the next one.
extension AppDelegate {
    /// Rewritten as the panes are read, so that a crash leaves them too (keepPanes).
    static let keptPanes = KeptPanes(in: .standard, as: Processes.name(of: getpid()) ?? UUID().uuidString, runs: Processes.runs)

    /// The most sessions not opened again that are kept from one launch to the next.
    private static let claudeSessionsLimit = 20

    /// Between two sessions opening again. Started together, their Claude Codes start their MCP servers at once, and an app
    /// that several of them launch (Xcode, for xcrun mcpbridge) answers all but the first with a "not responding" dialog.
    static let claudeSessionGap: TimeInterval = 5

    /// The sessions running in any window, or waiting for their turn to open again.
    var runningSessions: Set<String> { Set(windows.flatMap(\.sessions.keys)) }

    /// The window a list shows on as a sheet: the key window, or the window of the sheet that is key.
    var windowForSheet: TabbedWindow? {
        let key = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        return (key?.delegate as? TabbedWindow) ?? windows.first
    }

    /// File > Open Past Claude Session, which goes to a session's tab when one is picked that has one in any window (#734).
    @objc func showPastClaudeSessions(_ sender: Any?) {
        guard let window = windowForSheet else { return NSSound.beep() }
        // The last read may be a few seconds old.
        windows.forEach { $0.readClaude() }
        window.showPastClaudeSessions(running: runningSessions) { [weak self, weak window] session in
            // One running twice is in this window, as the list says.
            Self.goTo(session, in: [window].compactMap { $0 } + (self?.windows ?? []))
        }
    }

    /// Brings the pane with the Claude Code session forward, in its window and with the keyboard; false without one.
    static func goTo(_ session: String, in windows: [TabbedWindow]) -> Bool {
        for window in windows {
            guard let pane = window.sessions[session] else { continue }
            window.focus(pane)
            return true
        }
        return false
    }

    /// The toolbar's button for them, and File > Reopen Tabs from Last Time: they open in windows as they were (#436,
    /// LastPane.windows) and where those were (#511), split as they were and with their screens (TabbedWindow.reopenTabs),
    /// but for the sessions running again already; their Claude Codes start one at a time (ResumeTurns).
    @objc func reopenLastTabs(_ sender: Any?) {
        guard let key = (NSApp.keyWindow?.delegate as? TabbedWindow) ?? windows.first else { return NSSound.beep() }
        let reopening = LastPane.byWindow(LastPane.left(of: lastPanes, running: runningSessions,
                                                        exists: FileManager.default.fileExists(atPath:)))
        lastPanes = []
        guard !reopening.isEmpty else { return NSSound.beep() }
        let numbers = LastPane.windows(for: reopening.map { $0[0][0].window }, empty: windows.filter(\.isBlank).map(\.number),
                                       key: key.number)
        // Found before a new window opens, which takes a number too.
        let found = numbers.map { number in windows.first { $0.number == number } }
        var opened: [TabbedWindow] = []
        for (tabs, place) in zip(reopening, found) {
            let frame = LastPane.frame(for: tabs, inUse: place?.isBlank == false)
            if let frame { place?.move(to: frame) }
            let window = place ?? openWindow(behind: opened.last ?? key, at: frame) ?? key
            let count = window.reopenTabs(tabs.lazy.map { [self] panes -> [LastPane] in
                guard let id = panes[0].tab.flatMap(UUID.init(uuidString:)), let screens = closedTabs.read(id)?.screens else { return panes }
                return panes.map { config.claude && $0.session != nil ? $0 : $0.with(screens) }
            })
            // Those that could not open are still offered (#587).
            lastPanes += tabs.dropFirst(count).joined()
            opened.append(window)
        }
        // The key window stays in front, unless they all opened in others.
        let front = opened.contains { $0 === key } ? key : opened[0]
        front.bringForward()
        resumeTurns.begin()
    }

    /// A new window with its empty tab, behind the other, where one was if given; nil if its terminal could not start.
    private func openWindow(behind other: TabbedWindow, at frame: NSRect?) -> TabbedWindow? {
        let window = (try? makeWindow())?.delegate as? TabbedWindow
        window?.show(behind: other, at: frame)
        return window
    }

    /// Starts the next Claude Code from last time that waits for its turn, the front window's before the others'.
    func resumeNext() {
        Self.resumeNext(in: [front].compactMap { $0 } + windows)
    }

    /// Those in the tabs that show come first, in the windows' order.
    static func resumeNext(in windows: [TabbedWindow]) {
        _ = windows.contains { $0.resumeNext(inSelected: true) } || windows.contains { $0.resumeNext(inSelected: false) }
    }

    /// Keeps the panes for the next launch, with those offered. It runs as the panes are read, when a window closes and at
    /// quit, so the next launch offers what was open last however upaa stopped.
    func keepPanes() {
        guard !quitting else { return }
        Self.keptPanes.keep(panesToKeep(in: windows))
    }

    /// Keeps the screens of the panes too, less often, for when upaa ends without keeping the tabs (keepTabs).
    func keepScreens() {
        openScreens.write(windows.flatMap(\.openTabs), now: Date())
    }

    /// What the next launch offers with these windows open. One with only its empty tab, as a launch opens it, has nothing
    /// to offer: kept, there would be one more at each launch.
    func panesToKeep(in windows: [TabbedWindow]) -> [LastPane] {
        let open = windows.filter { !$0.isBlank }.flatMap { $0.lastPanes() }
        return LastPane.kept(open: open, offered: LastPane.left(of: lastPanes, running: Set(open.compactMap(\.session))),
                             limit: Self.claudeSessionsLimit)
    }
}
