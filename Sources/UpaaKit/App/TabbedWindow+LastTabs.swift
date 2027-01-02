import AppKit

/// Tabs opened again, from last time or closed ones, and what is kept of those open for the next launch.
extension TabbedWindow {
    /// Opens tabs again, from last time or closed ones: in order after the selected tab, or in place of the only one while
    /// nothing was done in it (#422), or else at the place given, each pane in its folder and each tab with its colors and
    /// splits (#383). Selects the first with a pane that gets the keyboard (#511), or else the first. A pane gets a new
    /// shell below the screen it had, in which nothing is run but its Claude Code. The tabs all show at once, but their
    /// Claude Codes wait for their turns (AppDelegate.resumeNext); tabs with none started yet show faded (#382). With
    /// claude = false, their panes are shells too. Returns how many opened: none after one that cannot. An open one is no
    /// longer among the closed tabs, so that it does not open from there as well.
    @discardableResult
    func reopenTabs(_ kept: some Sequence<[LastPane]>, at place: Int? = nil) -> Int {
        let claude = config().claude
        let blank = place == nil && isBlank ? tabs[0] : nil
        var opened: [Tab] = []
        var shown: Tab?
        var waiting: [(tab: Tab, pane: ObjectIdentifier, resuming: (session: String, cwd: String))] = []
        var failure: Error?
        for tabPanes in kept {
            let tree = PaneTree(tabPanes)
            var panes: [(terminal: TerminalView, kept: LastPane)] = []
            guard let top = tree.view({ pane in
                do {
                    let terminal = try makeTerminal(pane.cwd, pane.screen)
                    panes.append((terminal, pane))
                    return terminal
                } catch {
                    failure = error
                    return nil
                }
            }) else { break }
            // One of the folded ones (#815) opens when the others are gone.
            let open = panes.contains { !$0.kept.folded } ? panes.filter { !$0.kept.folded } : panes
            guard let focus = (open.first { $0.kept.focused } ?? open.first { $0.kept.session != nil } ?? open.first)?.terminal
            else { break }
            for pane in panes { watch(pane.terminal) }
            let tab = Tab(focus)
            tab.top = top
            tab.colors = tabPanes[0].colors
            tab.project = tabPanes[0].project
            // Selecting one groups the tabs, which can move those opened before it.
            let next = opened.last.flatMap { last in tabs.firstIndex { $0 === last } }.map { $0 + 1 }
            let wanted = next ?? place ?? selected + 1
            // Among the tabs of its project, so that the projects keep their order.
            let own = groups.groups.first { $0.project == tab.project }?.tabs
            tabs.insert(tab, at: own.map { min(max($0.lowerBound, wanted), $0.upperBound) } ?? wanted)
            opened.append(tab)
            if let id = tabPanes[0].tab.flatMap(UUID.init(uuidString:)) { closed.take(id) }
            select(tab)
            (top as? PaneSplit)?.size()
            fold(panes.filter { $0.kept.folded && $0.terminal !== focus }.map { $0.terminal })
            for (terminal, pane) in panes {
                if claude, let session = pane.session { waiting.append((tab, ObjectIdentifier(terminal), (session, pane.cwd))) }
            }
            if shown == nil, tabPanes.contains(where: \.focused) { shown = tab }
        }
        if let failure { onStartFailure?(StartFailure.reopen, failure) } else if opened.isEmpty { NSSound.beep() }
        guard let first = opened.first else { return 0 }
        tabs.removeAll { $0 === blank }
        select(shown ?? first)
        // Not before, as a tab selected starts its own at once, and other windows' may be starting.
        for (tab, pane, resuming) in waiting { tab.resuming[pane] = resuming }
        refresh()
        return opened.count
    }

    /// Types the command that resumes the pane's session from last time into its shell, if it still waits for its turn.
    func resume(_ pane: TerminalView) {
        guard let resuming = tab(of: pane)?.resuming.removeValue(forKey: ObjectIdentifier(pane)) else { return }
        pane.session.write(ClaudeCode.command(resuming: resuming.session) + Self.enter)
        onResume?()
        refresh()
    }

    /// Resumes the session of the pane that has the window's keyboard, not waiting for its turn.
    func resumeShown() {
        if selected < tabs.count { resume(tabs[selected].focus) }
    }

    /// Resumes the session of the first pane that waits for its turn, in the selected tab or else among all of them; false
    /// with none there.
    func resumeNext(inSelected: Bool) -> Bool {
        guard let next = (inSelected ? [tabs[selected]] : tabs).lazy.compactMap({ tab in
            ([tab.focus] + tab.panes).first { tab.resuming[ObjectIdentifier($0)] != nil }
        }).first else { return false }
        resume(next)
        return true
    }

    /// The panes to keep for the next launch, with their Claude Code sessions, running, as last read, or waiting for
    /// their turn to open again. With waitingOnly, those that wait and the shells beside them.
    func lastPanes(waitingOnly: Bool = false) -> [LastPane] {
        tabs.filter { !waitingOnly || !$0.resuming.isEmpty }.flatMap { tab in
            lastPanes(of: tab, waitingOnly: waitingOnly).map { pane in
                var pane = pane
                pane.focused = tab.panes[pane.index] === tab.focus && tabs.firstIndex { $0 === tab } == selected
                pane.frame = frame
                return pane
            }
        }
    }

    func lastPanes(of tab: Tab, waitingOnly: Bool = false) -> [LastPane] {
        tab.panes.enumerated().compactMap { index, pane -> LastPane? in
            let id = ObjectIdentifier(pane)
            if waitingOnly, tab.running(in: pane)?.session != nil { return nil }
            guard let cwd = tab.resuming[id]?.cwd ?? pane.session.cwd else { return nil }
            var kept = LastPane(session: tab.session(in: pane), cwd: cwd, colors: tab.colors,
                                window: number, tab: tab.id.uuidString, index: index,
                                places: PanePlace.way(to: tab.place(of: pane), in: tab.top), project: tab.project)
            kept.folded = tab.isFolded(pane)
            return kept
        }
    }

    /// Cmd-Shift-T. Opens the last closed tab again at the place it was kept at, split as it was, with a new shell in each
    /// pane's directory below the screen it had; the programs that ran in it are gone, except Claude Code, whose sessions the
    /// shells resume unless claude = false, the one with the keyboard at once.
    @objc func reopenClosedTab(_ sender: Any?) {
        reopen(nil)
    }

    /// An item of File > Recent Tabs, whose represented object is the tab's id.
    @objc func reopenRecentTab(_ sender: NSMenuItem) {
        reopen(sender.representedObject as? UUID)
    }

    private func reopen(_ id: UUID?) {
        guard let kept = closed.read(id) else { return NSSound.beep() }
        reopenTabs([kept.tab.panesToOpen(with: kept.screens)], at: min(max(kept.tab.index, 0), tabs.count))
        resumeShown()
    }
}
