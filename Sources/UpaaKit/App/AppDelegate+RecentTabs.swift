import AppKit

extension AppDelegate {
    /// The closed tabs that the list has, without those whose Claude Code sessions are open.
    private var recentTabs: [ClosedTabs.Tab] { closedTabs.openable(running: runningSessions) }
    var hasRecentTabs: Bool { !recentTabs.isEmpty }

    /// File > Choose from Recent Tabs: a sheet with the closed tabs, of which those chosen open together in its window, and
    /// their Claude Codes start one at a time (ResumeTurns).
    @objc func chooseRecentTabs(_ sender: Any?) {
        guard let window = windowForSheet else { return NSSound.beep() }
        window.chooseRecentTabs(recentTabs) { [weak self, weak window] ids in
            guard let self, let window else { return }
            // Read again: one may have opened in another window while the sheet showed.
            window.reopenTabs(closedTabs.take(ids, running: runningSessions))
            // The tab that shows does not wait for its turn, whose command would go into what is typed there.
            window.bringForward()
            resumeTurns.begin()
        }
    }
}
