import AppKit

/// What a window does as something happens in one of its panes.
extension TabbedWindow {
    /// Follows the pane's title, output, copies, focus and shell. Its shell exiting closes the pane.
    func watch(_ terminal: TerminalView) {
        terminal.session.onTitle = { [weak self] in self?.refresh(naming: false) }
        terminal.onOutput = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal), tab !== self.tabs[self.selected],
                  tab.unseen == nil, tab.claude == nil else { return }
            tab.unseen = .output
            self.refresh()
        }
        terminal.session.onBell = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal),
                  !tab.bell, !(NSApp.isActive && tab === self.tabs[self.selected]) else { return }
            tab.bell = true
            self.refresh()
            self.onBells?(.bell)
        }
        // A program's notification (#314): the mascot says it in the tab being looked at, the one shown in upaa's key
        // window. Another tab keeps it, with the bell's mark, until the tab is seen, and so does that tab with the
        // mascot off, until a key is pressed in it. With upaa behind other apps it goes to the app as well, for macOS's
        // notifications. A title of the program's own (OSC 777) comes before its words.
        terminal.session.onNotify = { [weak self, weak terminal] title, body in
            let words = [title, body].filter { !$0.isEmpty }.joined(separator: ": ")
            guard let self, let terminal, let tab = self.tab(of: terminal), !words.isEmpty else { return }
            if terminal.session.config?.mascot == true, self.isLookedAt(tab) { return self.say(words) }
            tab.notice = words
            tab.ended = nil
            tab.bell = true
            self.refresh()
            self.onBells?(.bell)
            if !NSApp.isActive { self.onNotice?(self.name(of: tab), words, terminal) }
        }
        // A long command ended (notify-on-command-finish, #496): a tab not looked at says how, in the place of a notification
        // from before, and with upaa behind other apps it goes to the app as well, as a notification does.
        terminal.session.onCommand = { [weak self, weak terminal] end in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            if end == nil, self.config().sshKeyWarning { SSHKeyWarning.check(terminal.session, warned: WarnedHosts(in: .standard)) }
            let pane = ObjectIdentifier(terminal)
            if tab.isFolded(terminal) {
                if end == nil { tab.endedFolded.remove(pane) } else { tab.endedFolded.insert(pane) }
                self.refresh()
            }
            if tab.ended?.pane == pane {
                tab.ended = nil
                self.refresh()
            }
            guard let end, self.config().notifyCommandFinish, end.isNews(claude: tab.claude, isLookedAt: self.isLookedAt(tab))
            else { return }
            tab.ended = (pane, end)
            self.refresh()
            if !NSApp.isActive { self.onNotice?(self.name(of: tab), end.notice, terminal) }
        }
        terminal.programFolder = { [weak self, weak terminal] in
            terminal.flatMap { self?.tab(of: $0)?.running(in: $0)?.directory }
        }
        terminal.onKey = { [weak self] in self?.seeBell() }
        terminal.output.onAsk = { [weak self, weak terminal] in
            if let self, let terminal { self.give(from: terminal) }
        }
        // An ssh gives up after a while, so a question of its bounces the Dock's icon too (#563), and opens a folded pane.
        terminal.questions.onChange = { [weak self, weak terminal] in
            if let self, let terminal, terminal.questions.current != nil { self.unfold(terminal) }
            self?.refresh()
            if terminal?.questions.current != nil { self?.onBells?(.question) }
        }
        terminal.session.onProgress = { [weak self] in self?.refresh() }
        // What Claude Code says it is doing (#350) changes the tab at once, as readClaude does a few seconds later
        // from its status file.
        terminal.session.onStatus = { [weak self, weak terminal] said in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            let had = tab.claude != nil
            let id = ObjectIdentifier(terminal)
            let last = tab.said[id]
            tab.said[id] = self.config().claude ? ClaudeReport(said) : nil
            let now = tab.status(of: terminal)
            if !had, now != nil { tab.unseen = tab.unseen?.afterClaudeStarts }
            if let now, now.isNews(after: last, file: tab.claudes[id]?.status), !self.isLookedAt(tab) {
                tab.unseen = Unseen(after: tab.unseen, claude: now)
            }
            self.refresh()
        }
        // Nothing else shows that a program's copy arrived, so the mascot says so (#320).
        terminal.session.onCopy = { [weak self] in self?.say(String(localized: "Copied.")) }
        terminal.session.onClipboardRead = { [weak self, weak terminal] in
            if let self, let terminal { self.askClipboardRead(terminal) }
        }
        terminal.onResize = { [weak self] in self?.showSize() }
        terminal.onFocus = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            tab.focus = terminal
            self.resume(terminal)
            self.refresh()
            self.readPanels()
        }
        terminal.session.onExit = { [weak self, weak terminal] in
            if let self, let terminal { self.closeByItself(terminal) }
        }
    }

    /// A program asks for the clipboard: asks each time, on this window (ClipboardQuestion). The program gets what Cmd-V
    /// pastes, so a copied file's path (#684). Without a text or a file on the clipboard it gets an empty one without a
    /// question, and so it does in a window that already shows a sheet, since a queued sheet could not be taken
    /// down (see allow). While the question shows, the tab has the bell's mark and counts in the Dock, whose icon bounces
    /// with upaa behind other apps.
    private func askClipboardRead(_ terminal: TerminalView) {
        guard let (text, files) = NSPasteboard.general.pasted, !text.isEmpty, let tab = tab(of: terminal),
              window.attachedSheet == nil else {
            return terminal.session.answerClipboardRead(nil)
        }
        let question = ClipboardQuestion(tab: name(of: tab), text: text, files: files)
        tab.asksClipboard = true
        refresh()
        onBells?(.bell)
        question.ask(on: window) { [weak self, session = terminal.session] answer in
            session.answerClipboardRead(answer)
            tab.asksClipboard = false
            // The tab may have closed under the question, and the window with it.
            if let self, self.tabs.contains(where: { $0 === tab }) { self.refresh() }
        }
    }
}
