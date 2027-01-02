import AppKit

/// Going through the tabs, in every window, where Claude Code waits for the user (#488).
extension AppDelegate {
    /// The space between the tab list's count and the list of the tabs under it.
    private static let listGap: CGFloat = 4

    /// The longest wait first.
    var waitingTabs: [WaitingTab] { WaitingTab.order(windows.flatMap(\.waitingTabs)) }

    /// The pane Show Next Waiting Tab goes to: the next where Claude Code waits after the one with the keyboard, or, with
    /// none waiting, one in a tab whose Claude Code finished and that has not been seen since.
    var nextWaitingPane: Int32? {
        let current = windows.flatMap(\.panes).first { $0.focused }?.pane.session.pid
        return WaitingTab.next(after: current, waiting: waitingTabs, finished: windows.flatMap(\.finishedPanes))
    }

    /// Shift-Cmd-A.
    @objc func showNextWaitingTab(_ sender: Any?) {
        guard let pane = nextWaitingPane else { return }
        show { $0.pane.session.pid == pane }
    }

    /// The tab list's count: lists the tabs under it, with what each asks and for how long. One picked is shown.
    @objc func listWaitingTabs(_ sender: NSView) {
        let menu = NSMenu()
        let now = Date()
        for tab in waitingTabs {
            let item = item(for: tab, title: tab.title)
            item.attributedTitle = tab.row(now: now)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -Self.listGap), in: sender)
    }

    /// A menu item that shows the tab.
    func item(for tab: WaitingTab, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(showWaitingTab(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = tab.pane
        return item
    }

    @objc private func showWaitingTab(_ item: NSMenuItem) {
        show { $0.pane.session.pid == item.representedObject as? Int32 }
    }
}
