import AppKit

/// The menu of upaa's icon in the Dock, which adds its own items, such as the windows and Quit (#808).
extension AppDelegate {
    /// New Window, and the tabs where Claude Code waits, the longest wait first. Nothing while an alert waits for its answer,
    /// as no window takes a key until then.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard sender.modalWindow == nil else { return nil }
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "New Window"), action: #selector(newWindow(_:)), keyEquivalent: "").target = self
        let waiting = waitingTabs
        if !waiting.isEmpty { menu.addItem(.separator()) }
        for tab in waiting { menu.addItem(item(for: tab, title: tab.line)) }
        return menu
    }
}
