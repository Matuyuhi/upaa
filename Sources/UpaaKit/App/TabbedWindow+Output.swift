import AppKit

/// Giving what a pane printed to a Claude Code in another pane of its tab (#702).
extension TabbedWindow {
    /// Edit > Ask Claude About Last Output (Shift-Cmd-E), also in a pane's menu: the focused pane's selected text, or else
    /// what its last command printed.
    @objc func askClaudeAboutOutput(_ sender: Any?) {
        let pane = tabs[selected].focus
        give(from: pane, selection: pane.session.selectionText())
    }

    /// The Claude Codes that can get what the pane printed: those in the other panes of its tab.
    func claudes(beside pane: TerminalView) -> [TerminalView] {
        guard let tab = tab(of: pane) else { return [] }
        return tab.panes.filter { $0 !== pane && tab.running(in: $0) != nil }
    }

    /// What the button on the pane's output goes by (PaneOutput.claude): one that takes the text comes before one that waits
    /// for the user.
    func claudeState(beside pane: TerminalView) -> ClaudeStatus? {
        let states = claudes(beside: pane).compactMap { tab(of: pane)?.state(of: $0) }
        return states.first { $0 != .asking } ?? states.first
    }

    /// The title that the menu item has for the focused pane, and whether it does something.
    var askItem: (title: String, isOn: Bool) {
        let pane = tabs[selected].focus
        let selects = pane.session.hasSelection
        let takes = claudeState(beside: pane).map { $0 != .asking } == true
        return (selects ? String(localized: "Ask Claude About Selection") : String(localized: "Ask Claude About Last Output"),
                takes && (selects || pane.output.last != nil))
    }

    /// Gives the selection, or without one the output, to the tab's Claude Code, or to the one picked in a menu when there are
    /// several. What each is doing is read again first, as the last read may be a few seconds old.
    func give(from pane: TerminalView, selection: String? = nil) {
        readClaude()
        let last = selection == nil ? pane.output.last : nil
        guard let text = selection.flatMap(TextForClaude.init(selection:)) ?? last?.text,
              claudeState(beside: pane).map({ $0 != .asking }) == true else {
            NSSound.beep()
            return refresh()
        }
        let deliver = { [weak self, weak pane] (claude: TerminalView) in
            guard let self, let pane else { return }
            // Its end alone, or one that is not all in view, is looked at first.
            if text.isCut || last.map({ !pane.output.isInView($0.output) }) == true {
                pane.output.show(text, id: last?.output.id) { [weak self, weak pane, weak claude] in
                    if let self, let pane, let claude { self.put(text, from: pane, id: last?.output.id, into: claude) }
                }
            } else {
                put(text, from: pane, id: last?.output.id, into: claude)
            }
        }
        let claudes = claudes(beside: pane)
        guard claudes.count > 1 else { return deliver(claudes[0]) }
        let menu = menu(of: claudes, beside: pane, onPick: deliver)
        menu.popUp(positioning: nil, at: pane.output.place(forMenuOf: menu.size), in: pane)
    }

    /// The Claude Codes by where they are and their titles. One that waits for the user is off.
    func menu(of claudes: [TerminalView], beside pane: TerminalView, onPick: @escaping (TerminalView) -> Void) -> NSMenu {
        let tab = tab(of: pane)
        func place(_ pane: TerminalView) -> NSRect {
            let view = tab?.place(of: pane) ?? pane
            return view.convert(view.bounds, to: nil)
        }
        let menu = ClosureMenu(claudes.map { claude in
            (PaneSide(of: place(claude), from: place(pane)).naming(claude.session.title ?? "Claude Code"), { onPick(claude) })
        })
        menu.autoenablesItems = false
        for (item, claude) in zip(menu.items, claudes) { item.isEnabled = tab?.state(of: claude) != .asking }
        return menu
    }

    /// Puts the text into the Claude Code's input, and the keyboard with it, for the user to go on and send. The Claude Code
    /// may have quit or asked something while a menu or the box was open.
    private func put(_ text: TextForClaude, from pane: TerminalView, id: UInt64?, into claude: TerminalView) {
        readClaude()
        guard claudes(beside: pane).contains(claude), let tab = tab(of: pane), tab.state(of: claude) != .asking else {
            NSSound.beep()
            return refresh()
        }
        focus(claude)
        // Refused by one that does not mark pastes, where each line break would be a Return.
        guard text.pastes.allSatisfy({ claude.session.paste($0, allowUnsafe: false) == .pasted }) else { return NSSound.beep() }
        if let id { pane.output.give(id) }
    }
}
