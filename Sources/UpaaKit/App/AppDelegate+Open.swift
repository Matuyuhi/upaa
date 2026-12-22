import AppKit

/// Folders and files opened with upaa (#252).
extension AppDelegate {
    /// A folder or file opened with upaa from Finder's Open With, the Dock icon or `open -a upaa` (Info.plist's
    /// CFBundleDocumentTypes). A folder opens in a new tab of the front window, or in the first window at launch. A program
    /// or script runs in a new tab in its folder once the user agrees, asked after the launch. Any other file, which
    /// `open -a upaa` can send, opens a tab in its folder: there is nothing to run.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                openTerminal(in: url.path, newWindow: false)
            } else if FileManager.default.isExecutableFile(atPath: url.path) {
                DispatchQueue.main.async { [weak self] in self?.run(url.path) }
            } else {
                openTerminal(in: url.deletingLastPathComponent().path, newWindow: false)
            }
        }
    }

    /// Services > New upaa Tab Here, for folders selected in Finder (Info.plist's NSServices).
    @objc func openTab(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        openFolders(from: pasteboard, newWindow: false, error: error)
    }

    /// Services > New upaa Window Here.
    @objc func openWindow(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        openFolders(from: pasteboard, newWindow: true, error: error)
    }

    private func openFolders(from pasteboard: NSPasteboard, newWindow: Bool, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = String(localized: "No folder to open.") as NSString
            return
        }
        for url in urls { openTerminal(in: url.path, newWindow: newWindow) }
    }

    /// A new tab in the folder, in the front window unless newWindow, or else in a new window; nil if it could not start.
    @discardableResult
    private func openTerminal(in folder: String, newWindow: Bool) -> TerminalView? {
        NSApp.activate(ignoringOtherApps: true)
        if !newWindow, let front { return front.openTab(in: folder) }
        guard let terminal = makeTerminal(cwd: folder), let window = makeWindow(first: terminal) else {
            NSSound.beep()
            return nil
        }
        show(window)
        return terminal
    }

    /// Runs the file in a new tab in its folder, once the user agrees: its path is typed into the shell, as Terminal runs a
    /// .command, so that the shell's startup files have set PATH, and the shell stays for its output.
    private func run(_ path: String) {
        // A control character would act as a key while the path is typed.
        guard !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return NSSound.beep() }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Run “\(TypedText.visible((path as NSString).lastPathComponent))” in a new tab?")
        alert.informativeText = TypedText.visible(path)
        if URL(fileURLWithPath: path).cameFromTheInternet {
            alert.informativeText += "\n\n" + String(localized: "This file came from the internet.")
        }
        alert.addButton(withTitle: String(localized: "Run"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn,
              let terminal = openTerminal(in: (path as NSString).deletingLastPathComponent, newWindow: false) else { return }
        terminal.session.write(TerminalView.shellEscaped(path) + TabbedWindow.enter)
    }
}
