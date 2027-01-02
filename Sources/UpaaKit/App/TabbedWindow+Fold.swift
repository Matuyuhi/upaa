import AppKit

/// Folding panes (#815): one leaves the tab's view, whose other panes get its room, and goes on behind its chip in the footer.
/// Its program is told of no new size, since a view out of its window keeps the size it has.
extension TabbedWindow {
    /// Window > Fold Pane (Shift-Cmd-M): opens the pane folded last, with the keyboard in it, or else folds one. Of two panes,
    /// one of them a Claude Code's, that is the other, whichever has the keyboard.
    @objc func toggleFold(_ sender: Any?) {
        let tab = tabs[selected]
        if let last = tab.folded.last { return show(last) }
        let others = tab.open.filter { tab.running(in: $0) == nil }
        if !fold([tab.open.count == 2 && others.count == 1 ? others[0] : tab.focus]) { NSSound.beep() }
    }

    /// Fold Pane in a pane's own menu, which has given it the keyboard.
    @objc func foldPane(_ sender: Any?) {
        if !fold([tabs[selected].focus]) { NSSound.beep() }
    }

    /// Folds panes of a tab. Without one of them open beside them it does nothing and returns false.
    @discardableResult
    func fold(_ panes: [TerminalView]) -> Bool {
        guard let first = panes.first, let tab = tab(of: first) else { return false }
        let left = tab.open.filter { !panes.contains($0) }
        guard !left.isEmpty else { return false }
        // Another pane folding leaves the zoomed one as it is, unless it is then the only one.
        if left.count == 1 || panes.contains(where: { $0 === tab.zoom?.pane }) { unzoom(tab) }
        measure(tab)
        // One that was never shown has no size yet.
        for pane in panes where pane.gridSize == (0, 0) { pane.fitGrid() }
        if panes.contains(tab.focus) {
            let next = left.first { tab.running(in: $0) != nil } ?? left[0]
            tab.focus = next
            // Also from a pane's find bar or a box over it.
            let keyboard = window.firstResponder as? NSView
            if panes.contains(where: { keyboard?.isDescendant(of: $0) == true }) { window.makeFirstResponder(next) }
        }
        tab.folded += panes.filter { !tab.isFolded($0) }
        arrange(tab)
        refresh()
        return true
    }

    /// Opens a folded pane again at its place. The keyboard stays where it is.
    func unfold(_ pane: TerminalView) {
        guard let tab = tab(of: pane), tab.isFolded(pane) else { return }
        unzoom(tab)
        measure(tab)
        tab.folded.removeAll { $0 === pane }
        tab.endedFolded.remove(ObjectIdentifier(pane))
        arrange(tab)
        refresh()
    }

    /// Gives the keyboard to a pane of the selected tab, which shows if it was folded or under a zoomed one.
    func show(_ pane: TerminalView) {
        unzoom(tabs[selected])
        unfold(pane)
        window.makeFirstResponder(pane)
    }

    /// Reads the shares of the tab's panes as they are laid out, before arrange changes which are.
    func measure(_ tab: Tab) {
        tab.top.window?.contentView?.layoutSubtreeIfNeeded()
        (tab.top as? PaneSplit)?.measure()
    }

    /// Puts the tab's panes that are not folded in their places, with their shares of the room.
    func arrange(_ tab: Tab) {
        let split = tab.top as? PaneSplit
        split?.arrange(without: tab.folded)
        split?.size()
    }

    /// What the footer's chips say of the tab's folded panes, in the panes' order.
    func folded(in tab: Tab) -> [FoldedPane] {
        guard !tab.folded.isEmpty else { return [] }
        let places = tab.places
        return places.filter { tab.isFolded($0.pane) }.map { pane, frame in
            FoldedPane(pane, claude: tab.state(of: pane), hasEnded: tab.endedFolded.contains(ObjectIdentifier(pane)),
                       frame: frame, tab: places.map { $0.frame })
        }
    }
}
