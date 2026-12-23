import AppKit

/// Copying, pasting and dropping files.
extension TerminalView {
    @objc func copy(_ sender: Any?) {
        _ = writeSelection(to: .general, types: [.string])
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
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
        let alert = NSAlert()
        alert.messageText = String(localized: "Paste text that may run commands?")
        alert.informativeText = String(localized: "The text contains a line break or a control sequence, so the shell may run it as soon as it is pasted.")
        alert.accessoryView = TypedLinesView(TypedLines(text))
        alert.addButton(withTitle: String(localized: "Paste"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Characters a shell reads as more than part of a word. Each gets a backslash in front in a dropped path, as in
    /// Ghostty, so that the path stays one argument.
    private static let shellSpecials = Set("\\ ()[]{}<>\"'`!#$&;|*?^~\t".unicodeScalars)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedPaths(sender).isEmpty ? [] : .copy
    }

    /// Files dropped from Finder (or any app) go in as their paths, escaped and with a space between them, pasted like
    /// text so that a program in bracketed paste mode (such as Claude Code) sees one paste.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = droppedPaths(sender)
        guard !paths.isEmpty else { return false }
        pasteText(paths.map(Self.shellEscaped).joined(separator: " "))
        return true
    }

    private func droppedPaths(_ sender: NSDraggingInfo) -> [String] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (urls as? [URL] ?? []).map(\.path)
    }

    /// The path with a backslash before each of shellSpecials, also for a file opened with upaa (AppDelegate.run).
    static func shellEscaped(_ path: String) -> String {
        var escaped = String.UnicodeScalarView()
        // By scalar, not by Character, as the shell reads it.
        for scalar in path.unicodeScalars {
            if shellSpecials.contains(scalar) { escaped.append("\\") }
            escaped.append(scalar)
        }
        return String(escaped)
    }
}
