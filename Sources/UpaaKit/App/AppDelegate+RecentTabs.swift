import AppKit

extension AppDelegate {
    /// File > Choose from Recent Tabs: a sheet with the closed tabs, of which those chosen open together in its window, and
    /// their Claude Codes start one at a time (ResumeTurns).
    @objc func chooseRecentTabs(_ sender: Any?) {
        guard let window = windowForSheet else { return NSSound.beep() }
        window.chooseRecentTabs(closedTabs.openable(running: runningSessions)) { [weak self, weak window] ids in
            guard let self, let window else { return }
            // Read again: one may have opened in another window while the sheet showed.
            window.reopenTabs(closedTabs.take(ids, running: runningSessions))
            resumeTurns.begin()
        }
    }
}
