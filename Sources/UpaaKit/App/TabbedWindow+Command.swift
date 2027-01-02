import AppKit

/// What the upaa command (RemoteControl) does in a window.
extension TabbedWindow {
    /// A pane with its tab's place, whether it has the keyboard, its directory as the tabs show it, and what its Claude
    /// Code is doing.
    typealias PaneEntry = (pane: TerminalView, tab: Int, focused: Bool, directory: String?, claude: ClaudeStatus?)

    /// Every pane, left to right in each tab.
    var panes: [PaneEntry] {
        var panes: [PaneEntry] = []
        for (index, tab) in tabs.enumerated() {
            for pane in tab.panes {
                panes.append((pane: pane, tab: index, focused: window.isKeyWindow && index == selected && pane === tab.focus,
                              directory: tab.directory(of: pane), claude: tab.state(of: pane)))
            }
        }
        return panes
    }

    func contains(_ pane: TerminalView) -> Bool {
        tab(of: pane) != nil
    }

    /// Changes the colors of the pane's tab (#302).
    func paint(_ pane: TerminalView, _ change: (inout TabColors) -> Void) {
        guard let tab = tab(of: pane) else { return }
        change(&tab.colors)
        refresh()
    }

    /// Selects the pane's tab and gives the pane the keyboard, opening it if it is folded.
    func focus(_ pane: TerminalView) {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(pane) }) else { return }
        if pane !== tabs[index].focus { unzoom(tabs[index]) }
        unfold(pane)
        tabs[index].focus = pane
        select(index)
        window.makeKeyAndOrderFront(nil)
    }

    /// Whether the upaa command may read, type into or close the pane, as its tab is set: at once when the tab allows or
    /// denies it, otherwise from a sheet that asks, Deny by default, on the window brought to the front, as it may be
    /// behind others. nil when the window already shows a sheet, since a sheet queued behind it could not be taken down
    /// when the command goes away. The sheet shows the text that the command would type, if any, line by line. Returns what
    /// takes the sheet down.
    func allow(_ pane: TerminalView, _ question: String, detail: String, typing text: String? = nil,
               answer: @escaping (Bool?) -> Void) -> (() -> Void)?
    {
        switch tab(of: pane)?.access {
        case .allow: answer(true)
        case .ask where window.attachedSheet != nil: answer(nil)
        case .ask:
            let alert = NSAlert()
            alert.messageText = question
            alert.informativeText = detail
            if let text { alert.accessoryView = TypedLinesView(TypedLines(text, keepsNewlines: true)) }
            alert.addButton(withTitle: String(localized: "Deny"))
            alert.addButton(withTitle: String(localized: "Allow"))
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: window) { answer($0 == .alertSecondButtonReturn) }
            return { [weak self] in
                if alert.window.sheetParent != nil { self?.window.endSheet(alert.window, returnCode: .cancel) }
            }
        case .deny, nil: answer(false)
        }
        return nil
    }
}
