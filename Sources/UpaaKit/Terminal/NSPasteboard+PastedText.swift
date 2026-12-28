import AppKit

/// What Cmd-V and a drop send into the shell, and what a program that asks for the clipboard gets.
extension NSPasteboard {
    /// The files copied or dragged in Finder (or any app), as their paths, escaped.
    var filePaths: [String] {
        let urls = readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map { TerminalView.shellEscaped($0.path) }
    }

    /// The paths of files with a space between them, whose text would be only their names, or else the text. For an image
    /// alone it is empty: Claude Code takes an empty paste as the sign to read the image from the clipboard itself, and a
    /// shell types nothing (#627). nil when there is nothing to paste.
    var pastedText: String? { pasted?.text }

    /// pastedText, and the paths it is made of when it is of files, from one look at the clipboard.
    var pasted: (text: String, files: [String])? {
        let files = filePaths
        if !files.isEmpty { return (files.joined(separator: " "), files) }
        if let text = string(forType: .string), !text.isEmpty { return (text, []) }
        return canReadObject(forClasses: [NSImage.self]) ? ("", []) : nil
    }

    /// The kinds of what a pane takes when it is dropped there.
    static let droppedTypes: [PasteboardType] = [.fileURL, .URL, .string]

    /// What a drop types: the paths of files, the addresses of links and of a web page's images, whose text may be only
    /// what they are called, or else the text (#735). nil for an image alone, since a program cannot read what is dragged
    /// itself, as it reads a copied one, and for an image that is written in the page: its address is all of it.
    var droppedText: String? {
        let files = filePaths
        if !files.isEmpty { return files.joined(separator: " ") }
        let links = readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        if links.contains(where: { $0.scheme == "data" }) { return nil }
        if !links.isEmpty { return links.map(\.absoluteString).joined(separator: " ") }
        guard let text = string(forType: .string), !text.isEmpty else { return nil }
        return text
    }

    /// Whether there is a file, a text or an image to paste, by the kinds of what is there, without reading it (#648).
    var canPaste: Bool {
        availableType(from: [.string]) != nil
            || canReadObject(forClasses: [NSURL.self, NSImage.self], options: [.urlReadingFileURLsOnly: true])
    }
}
