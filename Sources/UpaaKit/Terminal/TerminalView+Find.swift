import AppKit

/// The find bar over the terminal.
extension TerminalView {
    /// Cmd-F. Opens the find bar with the text it had, or takes the keyboard back to it, the text selected so that
    /// typing replaces it.
    @objc func showFindBar(_ sender: Any?) {
        let bar = findBar ?? makeFindBar()
        if !finding {
            finding = true
            session.find(bar.field.stringValue)
            bar.isHidden = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Chrome.animation
                bar.animator().alphaValue = 1
            }
            redraw()
        }
        window?.makeFirstResponder(bar.field)
        bar.field.selectText(nil)
    }

    /// Cmd-E, Use Selection for Find (#352): searches for the selected text, as Ghostty's search_selection does. The
    /// text also goes to the find pasteboard, which Cmd-G in other Mac apps searches for.
    @objc func useSelectionForFind(_ sender: Any?) {
        guard let text = session.selectionText() else { return }
        let found = NSPasteboard(name: .find)
        found.clearContents()
        found.setString(text, forType: .string)
        (findBar ?? makeFindBar()).field.stringValue = text
        // showFindBar searches only as it opens the bar.
        if finding {
            session.find(text)
            redraw()
        }
        showFindBar(sender)
    }

    /// Cmd-G, and Return in the find bar: the next older match. Opens the find bar while it is closed.
    @objc func findNextMatch(_ sender: Any?) {
        moveMatch(back: false)
    }

    /// Shift-Cmd-G, and Shift-Return in the find bar: the next newer match.
    @objc func findPreviousMatch(_ sender: Any?) {
        moveMatch(back: true)
    }

    private func moveMatch(back: Bool) {
        guard finding else { return showFindBar(nil) }
        session.findNext(back: back)
        redraw()
    }

    /// Escape or the close button. The matches are no longer marked, and the keyboard goes back to the terminal.
    private func closeFindBar() {
        guard finding, let bar = findBar else { return }
        finding = false
        session.find("")
        window?.makeFirstResponder(self)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            bar.animator().alphaValue = 0
        }) { [weak self] in
            if self?.finding == false { bar.isHidden = true }
        }
        redraw()
    }

    private func makeFindBar() -> FindBar {
        let bar = FindBar()
        bar.onChange = { [weak self] text in
            self?.session.find(text)
            self?.redraw()
        }
        bar.onMove = { [weak self] back in self?.moveMatch(back: back) }
        bar.onClose = { [weak self] in self?.closeFindBar() }
        // The pane is then the one that Cmd-W closes and the header names.
        bar.onFocus = { [weak self] in self?.onFocus?() }
        bar.alphaValue = 0
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: centerXAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.findBarInset),
        ])
        findBar = bar
        return bar
    }

    /// The find bar's distance from the pane's bottom.
    private static let findBarInset: CGFloat = 14
}
