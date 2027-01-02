import AppKit
import CUpaaCore

/// Giving what a pane printed to a Claude Code in another pane of its tab (#702).
extension TabbedWindow {
    /// Edit > Ask Claude About Last Output (Shift-Cmd-E), also in a pane's menu: the focused pane's selected text, or else
    /// what its last command printed, or the one that runs so far. In a Claude Code's pane without a selection, it gets what was
    /// printed beside it.
    @objc func askClaudeAboutOutput(_ sender: Any?) {
        let pane = tabs[selected].focus
        give(from: pane, selection: pane.session.selectionText())
    }

    /// The Claude Codes that can get what the pane printed: those in the other panes of its tab.
    func claudes(beside pane: TerminalView) -> [TerminalView] {
        guard let tab = tab(of: pane) else { return [] }
        return tab.panes.filter { $0 !== pane && tab.running(in: $0) != nil }
    }

    /// What a pane printed that can go to a Claude Code. That of a command that still runs has no id: it gets no mark, and its
    /// box stays as more is printed. Nor has a selection.
    typealias Given = (text: TextForClaude, isInView: Bool, id: UInt64?)

    /// The pane's last output, or what the command that runs in it has printed so far (#809): not a Claude Code, whose text
    /// is the conversation with it. The tab does not know of one that has just started, nor of any with claude = false, so that
    /// is looked up.
    func output(of pane: TerminalView) -> Given? {
        // Nothing of a folded pane (#815) is in view.
        let shows = tab(of: pane)?.isFolded(pane) != true
        if let last = pane.output.last { return (last.text, shows && pane.output.isInView(last.output), last.output.id) }
        guard tab(of: pane)?.running(in: pane) == nil, pane.session.foreground.flatMap({ ClaudeCode(pid: $0) }) == nil,
              let soFar = pane.output.soFar else { return nil }
        return (soFar.text, shows && pane.output.isInView(soFar.output), nil)
    }

    /// The other panes of its tab whose output can go into the pane's Claude Code.
    func outputs(beside claude: TerminalView) -> [TerminalView] {
        tab(of: claude)?.panes.filter { $0 !== claude && output(of: $0) != nil } ?? []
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
        let title = selects ? String(localized: "Ask Claude About Selection") : String(localized: "Ask Claude About Last Output")
        if !selects, tabs[selected].running(in: pane) != nil {
            return (title, tabs[selected].state(of: pane) != .asking && !outputs(beside: pane).isEmpty)
        }
        let takes = claudeState(beside: pane).map { $0 != .asking } == true
        return (title, takes && (selects || output(of: pane) != nil))
    }

    /// Gives the selection, or without one the output, to the tab's Claude Code, or to the one picked in a menu when there are
    /// several. What each is doing is read again first, as the last read may be a few seconds old.
    func give(from pane: TerminalView, selection: String? = nil) {
        readClaude()
        if selection == nil, tab(of: pane)?.running(in: pane) != nil { return bringOutput(to: pane) }
        let given: Given? = selection == nil ? output(of: pane)
            : selection.flatMap(TextForClaude.init(selection:)).map { (text: $0, isInView: true, id: nil) }
        guard let given, claudeState(beside: pane).map({ $0 != .asking }) == true else {
            NSSound.beep()
            return refresh()
        }
        pick(from: claudes(beside: pane), beside: pane) { [weak self, weak pane] claude in
            if let self, let pane { give(given, from: pane, to: claude) }
        }
    }

    /// Gives the output beside the Claude Code to it, or the one picked in a menu when there are several.
    private func bringOutput(to claude: TerminalView) {
        let panes = outputs(beside: claude)
        guard let tab = tab(of: claude), tab.state(of: claude) != .asking, !panes.isEmpty else {
            NSSound.beep()
            return refresh()
        }
        pick(from: panes, beside: claude) { [weak self, weak claude] pane in
            guard let self, let claude else { return }
            // The pane's next command may have started while a menu was open.
            guard let given = output(of: pane) else {
                NSSound.beep()
                return refresh()
            }
            // What goes is seen, also from a Claude Code that fills the tab.
            unzoom(tab)
            window.makeFirstResponder(claude)
            give(given, from: pane, to: claude, returningTo: claude)
        }
    }

    /// Calls then with the only one of the panes, or with the one picked in a menu on the pane they are beside.
    private func pick(from panes: [TerminalView], beside pane: TerminalView, then: @escaping (TerminalView) -> Void) {
        guard panes.count > 1 else { return then(panes[0]) }
        let menu = menu(of: panes, beside: pane, onPick: then)
        menu.popUp(positioning: nil, at: pane.output.place(forMenuOf: menu.size), in: pane)
    }

    /// The text goes at once, but its end alone, or an output that is not all in view, is looked at first. The asker gets the
    /// keyboard back when it does not go, the pane without one. A folded pane's shows over the Claude Code instead, whose own
    /// output has nothing to do with the box.
    private func give(_ given: Given, from pane: TerminalView, to claude: TerminalView, returningTo asker: TerminalView? = nil) {
        guard given.text.isCut || !given.isInView else { return put(given, from: pane, into: claude) }
        let isFolded = tab(of: pane)?.isFolded(pane) == true
        let output = (isFolded ? claude : pane).output
        output.show(given.text, id: isFolded ? nil : given.id, returningTo: asker) { [weak self, weak pane, weak claude] in
            if let self, let pane, let claude { put(given, from: pane, into: claude) }
        }
    }

    /// The panes by where they are, with a small map, and what is in them: a Claude Code's title, or the command that printed
    /// the output. One that waits for the user is off.
    func menu(of panes: [TerminalView], beside pane: TerminalView, onPick: @escaping (TerminalView) -> Void) -> NSMenu {
        let tab = tab(of: pane)
        func place(_ pane: TerminalView) -> NSRect { tab?.frame(of: pane) ?? pane.bounds }
        let named = panes.map { other -> (title: String, frame: NSRect) in
            let command = tab?.running(in: other) == nil ? output(of: other)?.text.shortCommand : nil
            return (command ?? other.session.title ?? "Claude Code", place(other))
        }
        let menu = ClosureMenu(zip(panes, named).map { other, name in
            (PaneSide(of: name.frame, from: place(pane)).naming(name.title), { onPick(other) })
        })
        menu.autoenablesItems = false
        let frames = tab?.places.map { $0.frame } ?? [], spoken = PaneSide.spoken(named, from: place(pane))
        for (index, item) in menu.items.enumerated() {
            item.isEnabled = tab?.state(of: panes[index]) != .asking
            item.image = PaneMap.image(of: frames, marking: named[index].frame)
            // macOS 27 hides the images of menu items by itself.
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
            // VoiceOver reads this, and not a label, in place of the title (tried on macOS 27.0.1).
            item.setAccessibilityTitle(spoken[index])
        }
        return menu
    }

    /// Puts the text into the Claude Code's input, and the keyboard with it, for the user to go on and send. The Claude Code
    /// may have quit or asked something while a menu or the box was open.
    private func put(_ given: Given, from pane: TerminalView, into claude: TerminalView) {
        readClaude()
        guard claudes(beside: pane).contains(claude), let tab = tab(of: pane), tab.state(of: claude) != .asking else {
            NSSound.beep()
            return refresh()
        }
        focus(claude)
        // Refused by one that does not mark pastes, where each line break would be a Return.
        guard given.text.pastes.allSatisfy({ claude.session.paste($0, allowUnsafe: false) == .pasted }) else { return NSSound.beep() }
        if let id = given.id { pane.output.give(id) }
    }
}
