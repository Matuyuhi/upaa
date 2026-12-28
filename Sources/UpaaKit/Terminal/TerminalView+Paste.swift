import AppKit

/// Copying, pasting and dropping.
extension TerminalView {
    @objc func copy(_ sender: Any?) {
        copySelection(to: .general, from: sender)
    }

    /// Nothing stays selected after a key without Cmd, such as Ctrl-C (ctrl+c=copy_to_clipboard): pressed again, it goes to
    /// the program, as Copy is off then (#673).
    func copySelection(to pasteboard: NSPasteboard, from sender: Any?) {
        guard writeSelection(to: pasteboard, types: [.string]), let item = sender as? NSMenuItem, !item.keyEquivalent.isEmpty,
              !item.keyEquivalentModifierMask.contains(.command) else { return }
        session.selectNone()
        redraw()
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.pastedText else { return }
        pasteText(text)
    }

    /// The text last selected with the mouse in any pane, for Edit > Paste Selection. As Ghostty's copy-on-select does on
    /// macOS, selecting keeps it here and leaves the clipboard as it is.
    static var lastSelection: String?

    /// Shift-Cmd-V, as in Ghostty: pastes the text last selected.
    @objc func pasteSelection(_ sender: Any?) {
        guard let text = Self.lastSelection, !text.isEmpty else { return }
        pasteText(text)
    }

    /// Pastes text into the shell, asking first when it could run a command by itself.
    private func pasteText(_ text: String) {
        if session.paste(text, allowUnsafe: false) == .rejected, confirmUnsafePaste(text) {
            _ = session.paste(text, allowUnsafe: true)
        }
    }

    /// Asks before pasting text that could run a command as soon as it is pasted, showing its lines.
    private func confirmUnsafePaste(_ text: String) -> Bool {
        // After a drop, the app that the text came from is still in front.
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Paste text that may run commands?")
        alert.informativeText = String(localized: "The text contains a line break or a control sequence, so the shell may run it as soon as it is pasted.")
        alert.accessoryView = TypedLinesView(TypedLines(text))
        alert.addButton(withTitle: String(localized: "Paste"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Characters a shell reads as more than part of a word. Each gets a backslash in front in a path, as in Ghostty, so
    /// that the path stays one argument.
    private nonisolated static let shellSpecials = Set("\\ ()[]{}<>\"'`!#$&;|*?^~".unicodeScalars)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.droppedText == nil ? [] : .copy
    }

    /// What is dropped is pasted like text, so that a program in bracketed paste mode (such as Claude Code) sees one paste,
    /// and a text that could run a command asks first.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = sender.draggingPasteboard.droppedText else { return false }
        // Once the drag has ended, or the question would keep the app that it came from waiting for the answer. Not on the
        // main queue, which would stand still under the question, and with it every pane and the upaa command.
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated { self?.pasteText(text) }
        }
        return true
    }

    /// The path with a backslash before each of shellSpecials and with control characters in single quotes, also for a
    /// file opened with upaa (AppDelegate.run).
    nonisolated static func shellEscaped(_ path: String) -> String {
        var escaped = String.UnicodeScalarView()
        // By scalar, not by Character, as the shell reads it.
        for scalar in path.unicodeScalars {
            let isControl = scalar.properties.generalCategory == .control
            if isControl { escaped.append("'") } else if shellSpecials.contains(scalar) { escaped.append("\\") }
            escaped.append(scalar)
            if isControl { escaped.append("'") }
        }
        return String(escaped)
    }
}
