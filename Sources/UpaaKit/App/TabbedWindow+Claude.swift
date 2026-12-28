import AppKit

/// Claude Code in the window's tabs: starting it, and what it is doing.
extension TabbedWindow {
    /// Opens a tab as newTab does, or in the folder of an item of File > New Claude Tab In, and starts Claude Code in it
    /// (#146).
    @objc func newClaudeTab(_ sender: Any?) {
        openClaudeTab(in: (sender as? NSMenuItem)?.representedObject as? String)
    }

    /// File > New Claude Tab In > Choose Folder.
    @objc func chooseClaudeFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.beginSheetModal(for: window) { [weak self] in
            if $0 == .OK, let folder = panel.url?.path { self?.openClaudeTab(in: folder) }
        }
    }

    /// The panes by the Claude Code sessions in them, running or waiting for their turn to open again.
    var sessions: [String: TerminalView] {
        Dictionary(tabs.flatMap { tab in tab.panes.compactMap { pane in tab.session(in: pane).map { ($0, pane) } } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// The past sessions as a sheet on this window; the one picked opens in a new tab (#148), unless goTo finds it in one,
    /// in any window, by then (#734).
    func showPastClaudeSessions(running: Set<String>, goTo: @escaping (String) -> Bool) {
        guard listSheet == nil else { return NSSound.beep() }
        listSheet = PastSessions.show(on: window, running: running, here: Set(sessions.keys), onOpen: { [weak self] in
            if !goTo($0.session) { self?.openClaudeTab(in: $0.folder, resuming: $0.session) }
        }, onClose: { [weak self] in self?.listSheet = nil })
    }

    /// Opens a tab in the folder, or else the focused pane's, and starts Claude Code in it, resuming the session if given.
    func openClaudeTab(in folder: String?, resuming session: String? = nil) {
        guard let terminal = attempt(StartFailure.newTab, { try openTab(after: tabs[selected].focus, in: folder) }) else { return }
        terminal.session.write(ClaudeCode.command(resuming: session) + Self.enter)
    }

    /// What the tab list says of a Claude Code that waits for the user: what for, when it said (#350).
    static func asking(_ need: ClaudeReport.Need?) -> String {
        switch need {
        case .permission?: String(localized: "Claude wants permission")
        case .answer?: String(localized: "Claude has a question")
        case .login?: String(localized: "Claude needs a login")
        case .ssh?: String(localized: "ssh has a question")
        case .unsaid?, nil: String(localized: "Claude is waiting")
        }
    }

    /// The header's capsule while the tab's Claude Code waits for the user, nil otherwise: as the tab list says it, or,
    /// with the line Claude Code said, what for in short and the line (#350, design 2).
    func waiting(in tab: Tab) -> (words: String, line: String)? {
        guard tab.claude == .asking else { return nil }
        guard let said = tab.asking, !said.message.isEmpty else { return (Self.asking(tab.asking?.need), "") }
        return (said.need.words, said.message)
    }

    /// What the tab list's dot says to VoiceOver: why the tab has it (#169), nil without one. A Claude Code that waits
    /// for the user has it while it waits, even in the selected tab (#233). Claude Code that has gone back to work
    /// since it finished still finished a turn that was not seen. A bell not seen yet comes before output, and the
    /// dot is a bell then (#270); with a program's notification, it says the notification (#314). A question about the
    /// clipboard that shows comes before those (#356), and how a long command ended after them.
    func dot(of tab: Tab) -> String? {
        if tab.claude == .asking {
            return tab.asking?.need == .ssh ? Self.asking(.ssh) : String(localized: "Claude is waiting")
        }
        if tab.asksClipboard { return String(localized: "A program asks to read the clipboard") }
        if tab.bell { return tab.notice ?? String(localized: "Bell") }
        return tab.ended?.command.line ?? tab.unseen?.words
    }

    /// A Claude Code tab gets the dot once its turn ends, or it starts to ask for an answer, while it is not looked at,
    /// not for its output (watch), so the output before Claude Code was first read does not count. With Claude Code in
    /// several panes, any one's change counts, even while another works. With claude = false none is read, so the
    /// tabs show no Claude Code, keep no session and follow the shells' directories.
    func readClaude() {
        guard config().claude else {
            for tab in tabs {
                tab.claudes = [:]
                tab.said = [:]
            }
            return
        }
        for tab in tabs {
            let now = claudes(in: tab)
            if tab.claude == nil, !now.isEmpty { tab.unseen = tab.unseen?.afterClaudeStarts }
            // A pane whose Claude Code says what it is doing had its change counted when it said it.
            for (id, claude) in now where !isLookedAt(tab) && tab.said[id] == nil
                && claude.status.isNews(after: nil, file: tab.claudes[id]?.status) {
                tab.unseen = Unseen(after: tab.unseen, claude: claude.status)
            }
            tab.claudes = now
        }
    }

    /// The Claude Codes running in the tab's panes now.
    func claudes(in tab: Tab) -> [ObjectIdentifier: ClaudeCode] {
        Dictionary(uniqueKeysWithValues: tab.panes.compactMap { pane in
            let id = ObjectIdentifier(pane)
            return pane.session.foreground.flatMap { ClaudeCode(pid: $0, after: tab.claudes[id]) }.map { (id, $0) }
        })
    }

    /// A program that ended without taking its progress off leaves it in the terminal (libghostty-vt keeps it until a
    /// reset), so it goes once the pane's shell is back at its prompt (#314). So does what Claude Code said it was doing
    /// (#350), which upaa's startup files take off at the prompt, but bash's does not. On the far side of ssh, one that was
    /// killed or cut off says nothing, so the silence of one at work is followed (#410), without the time the Mac slept.
    func endReports() {
        let now = ProcessInfo.processInfo.systemUptime
        for tab in tabs {
            for pane in tab.panes where pane.session.foreground == nil {
                pane.session.progress = nil
                tab.said[ObjectIdentifier(pane)] = nil
            }
            let panes = Set(tab.panes.map(ObjectIdentifier.init))
            tab.said = tab.said.filter { panes.contains($0.key) }
            for pane in tab.panes {
                tab.said[ObjectIdentifier(pane)]?.follow(received: pane.session.received, now: now)
            }
        }
    }
}
