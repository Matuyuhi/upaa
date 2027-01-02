import AppKit

/// Closing panes, tabs and the window: asking first while a program runs in them, and keeping the tabs to open again.
extension TabbedWindow {
    /// Closes the focused pane, and the tab with its last pane, asking first while it runs a program. With a panel in
    /// front, closes that instead.
    @objc func closePane(_ sender: Any?) {
        if let panelInFront { return panelInFront.performClose(sender) }
        let tab = tabs[selected]
        let pane = tab.focus
        ask(closing(tab: pane === tab.top), about: [pane]) { [weak self] in self?.close(pane) }
    }

    /// Cmd-Option-W, as in Ghostty: closes the selected tab with all its panes.
    @objc func closeTab(_ sender: Any?) {
        askToClose(tab: selected)
    }

    /// The window with a close button in front of this one, when it is a panel, such as About upaa or the color picker. A
    /// panel is not a main window, so the menus' commands go on from it to this window.
    var panelInFront: NSWindow? {
        guard let key = NSApp.keyWindow, key !== window, key.styleMask.contains(.closable) else { return nil }
        return key
    }

    /// Closes the tab, asking first while one of its panes runs a program.
    func askToClose(tab index: Int) {
        let tab = tabs[index]
        ask(closing(tab: true), about: tab.panes) { [weak self] in
            if let self, let index = self.tabs.firstIndex(where: { $0 === tab }) { self.closeTab(at: index) }
        }
    }

    /// The question before closing a pane, or a whole tab when tab is true, named by what goes: the window when it is
    /// the last tab.
    private func closing(tab: Bool) -> String {
        !tab ? String(localized: "Close this pane?")
            : tabs.count > 1 ? String(localized: "Close this tab?") : String(localized: "Close this window?")
    }

    /// The programs running in the panes, other than their shells, in the foreground or not.
    var running: [String] { tabs.flatMap(\.panes).flatMap(\.session.programs) }

    /// Does then at once when no pane among panes runs a program other than its shell; otherwise asks first, in a
    /// sheet, as Terminal does, since closing ends those programs.
    func ask(_ question: String, about panes: [TerminalView], then: @escaping () -> Void) {
        let running = panes.flatMap(\.session.programs)
        guard !running.isEmpty else { return then() }
        EndingAlert.make(question, button: String(localized: "Close"), running: running).beginSheetModal(for: window) {
            if $0 == .alertFirstButtonReturn { then() }
        }
    }

    /// Closes the pane; a tab's last pane closes the tab, and the last tab closes the window.
    /// A view and its session go away once they leave the window, which ends the shell.
    func close(_ terminal: TerminalView) {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(terminal) }) else { return }
        let tab = tabs[index]
        let left = tab.open.filter { $0 !== terminal }
        // Another pane closing leaves the zoomed one as it is, unless it would be the last.
        if terminal === tab.zoom?.pane || left.count == 1 { unzoom(tab) }
        guard let split = tab.split(with: terminal) else { return closeTab(at: index) }
        // With only folded ones left, the last of them shows in its place.
        if left.isEmpty, let last = tab.folded.last { unfold(last) }
        measure(tab)
        let wasFolded = tab.isFolded(terminal)
        tab.folded.removeAll { $0 === terminal }
        tab.endedFolded.remove(ObjectIdentifier(terminal))
        tab.resuming[ObjectIdentifier(terminal)] = nil
        split.remove(terminal)
        if split.parts.count == 1 {
            replace(split, with: split.parts[0], in: tab)
        } else if !wasFolded {
            split.equalize()
        }
        // The only one left of two has the split's place already.
        if split.parts.count > 1 || !tab.folded.isEmpty { arrange(tab) }
        if tab.focus === terminal { tab.focus = tab.open[0] }
        // The window has the keyboard itself once the view that had it is gone. In another pane, or its find bar, it stays.
        if index == selected, window.firstResponder === window { window.makeFirstResponder(tab.focus) }
        refresh()
    }

    /// Closes a pane that the user does not close here: its shell ended, or for `upaa close`. The keyboard goes to no other pane
    /// while it is in the box of a question of ssh's (PaneQuestions), or after one that went by itself.
    func closeByItself(_ terminal: TerminalView) {
        let staysAway = window.firstResponder === window || terminal.questions.box?.hasKeyboard == true
        close(terminal)
        if staysAway { window.makeFirstResponder(nil) }
    }

    private func closeTab(at index: Int) {
        unzoom(tabs[index])
        keep(tabs[index], at: index)
        // The last one goes with the window, so that it is there for the next launch if upaa ends with it (#422).
        guard tabs.count > 1 else { return window.close() }
        tabs[index].top.removeFromSuperview()
        let current = tabs[selected]
        tabs.remove(at: index)
        // The tab that shows stays as it is when another one closes: what has the keyboard in it, and its mark, since the
        // user may not be looking.
        if let place = tabs.firstIndex(where: { $0 === current }) {
            selected = place
            return refresh()
        }
        // The one after a selected tab that closed, passing over those put away.
        let shown = groupsShown.shown
        select(shown.first { $0 >= index } ?? shown.last ?? min(index, tabs.count - 1))
    }

    /// Remembers a menu that opened on this window, from a click or a key in it, or on the main window from elsewhere, such as
    /// the menu bar, whose own menus stay.
    @objc func menuOpened(_ notification: Notification) {
        let clicked = NSApp.currentEvent?.window
        guard window === (clicked?.delegate is TabbedWindow ? clicked : NSApp.mainWindow),
              let menu = notification.object as? NSMenu, menu !== NSApp.mainMenu else { return }
        openMenu = menu
    }

    /// Keeps a closing tab for Cmd-Shift-T, with the sessions of its Claude Codes, read while they still run.
    private func keep(_ tab: Tab, at index: Int) {
        if config().claude { tab.claudes = claudes(in: tab) }
        guard let open = asKept(tab) else { return }
        closed.add(id: open.id, title: open.title, index: index, screens: open.screens(), panes: open.panes, pane: open.pane)
    }

    /// Keeps every tab for Cmd-Shift-T, the last tab newest. The window is gone, so their places in it mean nothing in
    /// another: each is kept at the first place, so that opened one by one, the newest first, they come back side by
    /// side at the start of the window, in the order they had (#224).
    func keepTabs() {
        guard !isBlank else { return }
        for tab in tabs { keep(tab, at: 0) }
    }

    /// Whether it has only the empty tab it opened with, in which nothing was done yet.
    var isBlank: Bool { tabs.count == 1 && tabs[0].panes.allSatisfy(\.session.isBlank) }

    /// The tabs as keepTabs would keep them now, for the launch after a crash (OpenScreens).
    var openTabs: [OpenTab] { isBlank ? [] : tabs.compactMap(asKept) }

    /// A tab whose shell has exited has no directory to open again in, and is not kept. The keyboard goes to the first pane
    /// with a session when it opens again (the focused pane before the others), so that the session starts at once; with
    /// none, to the focused pane.
    private func asKept(_ tab: Tab) -> OpenTab? {
        let panes = lastPanes(of: tab)
        let focused = panes.first { tab.panes[$0.index] === tab.focus }
        guard let pane = ([focused].compactMap { $0 } + panes).first(where: { $0.session != nil }) ?? focused else { return nil }
        return OpenTab(id: tab.id, title: name(of: tab), panes: panes, pane: pane, sessions: tab.panes.map(\.session))
    }
}
