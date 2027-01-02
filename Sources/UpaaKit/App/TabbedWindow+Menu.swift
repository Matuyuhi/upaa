import AppKit

/// What the menus and the toolbar's buttons do in a window, and which menu items are on.
extension TabbedWindow: NSMenuItemValidation {
    /// Opens a tab to the right of the selected one, in the focused pane's directory.
    @objc func newTab(_ sender: Any?) {
        attempt(StartFailure.newTab) { try openTab(after: tabs[selected].focus) }
    }

    /// The closed tabs as a sheet on this window; onOpen gets the ids of those chosen (#512).
    func chooseRecentTabs(_ tabs: [ClosedTabs.Tab], onOpen: @escaping (Set<UUID>) -> Void) {
        guard listSheet == nil else { return NSSound.beep() }
        listSheet = RecentTabsList.show(on: window, tabs: tabs, onOpen: onOpen) { [weak self] in self?.listSheet = nil }
    }

    @objc func showNextTab(_ sender: Any?) {
        guard let next = groupsShown.next(after: selected) else { return NSSound.beep() }
        select(next)
    }

    @objc func showPreviousTab(_ sender: Any?) {
        guard let previous = groupsShown.previous(before: selected) else { return NSSound.beep() }
        select(previous)
    }

    /// Cmd-1 to Cmd-9, from the menu item's tag. Cmd-9 is the last tab.
    @objc func showTab(_ sender: NSMenuItem) {
        let shown = groupsShown.shown
        guard let index = sender.tag == 9 ? shown.last : shown.dropFirst(sender.tag - 1).first else { return NSSound.beep() }
        select(index)
    }

    /// The toolbar's find button, and Cmd-F while no pane has the keyboard: the focused pane's find bar.
    @objc func showFindBar(_ sender: Any?) {
        tabs[selected].focus.showFindBar(sender)
    }

    /// Cmd-J. Shows the right panel with the changes, or hides it if it shows them, as AppKit animates a split view's
    /// panel.
    @objc func toggleSidePanel(_ sender: Any?) {
        togglePanel(links: false)
    }

    /// Shift-Cmd-J. Shows the right panel with the links, or hides it if it shows them.
    @objc func toggleLinksPanel(_ sender: Any?) {
        togglePanel(links: true)
    }

    /// Option-Cmd-J, and the usage buttons: shows or hides the AI tools' usage, under the tab list, or with the tabs
    /// along the top in a popover under the toolbar's button.
    @objc func toggleUsagePanel(_ sender: Any?) {
        if columns.splitViewItems[0].isCollapsed {
            toolbar.toggleUsage()
        } else {
            tabList.toggleUsage()
        }
        readPanels()
    }

    /// The toolbar's panel button, and the ✕ in the panel's heading: hides the panel, or shows it with the view it last had.
    @objc func togglePanel(_ sender: Any?) {
        togglePanel(links: sidePanel.showsLinks)
    }

    /// The changes and links buttons: shows that view, or hides the panel if it shows it.
    @objc func switchPanel(_ sender: NSToolbarItemGroup) {
        togglePanel(links: sender.selectedIndex == 1)
    }

    private func togglePanel(links: Bool) {
        let switched = sidePanel.toggle(links: links, beside: tabs[selected].open)
        toolbar.showPanelSwitch()
        // A panel that opens reads in placeTabs, and one that closes needs nothing new.
        if switched { readPanels() }
    }

    /// The toolbar's update button: the notice, in a sheet under the title bar (#187), the same with the tabs on the side
    /// or along the top. Escape closes it, and Later takes the button away too.
    @objc func showUpdate(_ sender: Any?) {
        guard update.noticed != nil, updateNotice == nil else { return }
        window.contentViewController?.presentAsSheet(UpdateNotice(update))
    }

    /// View > Changes Panel and Links Panel have a checkmark while their view shows, and Usage while it shows under the
    /// tabs, and Zoom Pane while a pane is zoomed; the three are off while the config turns their view off. Reopen Closed
    /// Tab is off with none, the items that show another pane with none there (#274), and those that size or zoom panes
    /// without a divider to move. Fold Pane opens the last one while there is a folded one. Close Tab is off with a panel in
    /// front, and Ask Claude About Last Output (or Selection) with nothing to give or no Claude Code to take it.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(closeTab(_:)) { return panelInFront == nil }
        if item.action == #selector(askClaudeAboutOutput(_:)) {
            let ask = askItem
            item.title = ask.title
            return ask.isOn
        }
        if item.action == #selector(reopenClosedTab(_:)) { return !closed.tabs.isEmpty }
        if item.action == #selector(showNextPane(_:)) || item.action == #selector(showPreviousPane(_:)) {
            return tabs[selected].panes.count > 1
        }
        if item.action == #selector(showPane(_:)) { return NSRectEdge(rawValue: UInt(item.tag)).flatMap(pane(toward:)) != nil }
        if item.action == #selector(resizePane(_:)) { return NSRectEdge(rawValue: UInt(item.tag)).flatMap(divider(toward:)) != nil }
        if item.action == #selector(equalizePanes(_:)) || item.action == #selector(foldPane(_:)) { return tabs[selected].open.count > 1 }
        if item.action == #selector(toggleZoom(_:)) {
            item.state = tabs[selected].zoom != nil ? .on : .off
            return tabs[selected].open.count > 1
        }
        if item.action == #selector(toggleFold(_:)) {
            item.title = tabs[selected].folded.isEmpty ? String(localized: "Fold Pane") : String(localized: "Open Folded Pane")
            return tabs[selected].panes.count > 1
        }
        if item.action == #selector(toggleSidePanel(_:)) || item.action == #selector(toggleLinksPanel(_:)) {
            let isLinks = item.action == #selector(toggleLinksPanel(_:))
            item.state = sidePanel.isOpen && sidePanel.showsLinks == isLinks ? .on : .off
            return isLinks ? config().linksPanel : config().changesPanel
        }
        if item.action == #selector(toggleUsagePanel(_:)) {
            let shown = columns.splitViewItems[0].isCollapsed ? toolbar.usage.isShown : tabList.showsUsage
            item.state = shown ? .on : .off
            return config().usagePanel
        }
        return true
    }
}
