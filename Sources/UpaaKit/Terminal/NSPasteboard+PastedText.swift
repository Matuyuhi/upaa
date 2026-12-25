import AppKit

/// What Cmd-V and a drop send into the shell, and what a program that asks for the clipboard gets.
@MainActor
extension NSPasteboard {
    /// The files copied or dragged in Finder (or any app), as their paths, escaped and with a space between them. nil
    /// without a file.
    var filePaths: String? {
        let urls = readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.isEmpty ? nil : urls.map { TerminalView.shellEscaped($0.path) }.joined(separator: " ")
    }

    /// The paths of files, whose text would be only their names, or else the text. For an image alone it is empty: Claude
    /// Code takes an empty paste as the sign to read the image from the clipboard itself, and a shell types nothing (#627).
    /// nil when there is nothing to paste.
    var pastedText: String? {
        if let paths = filePaths { return paths }
        if let text = string(forType: .string), !text.isEmpty { return text }
        return canReadObject(forClasses: [NSImage.self]) ? "" : nil
    }

    /// Whether there is a file, a text or an image to paste, by the kinds of what is there, without reading it (#648).
    var canPaste: Bool {
        availableType(from: [.string]) != nil
            || canReadObject(forClasses: [NSURL.self, NSImage.self], options: [.urlReadingFileURLsOnly: true])
    }
}
