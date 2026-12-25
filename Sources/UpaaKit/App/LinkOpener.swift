import AppKit

/// Opens links in the browser (#254): a trusted domain's at once, after a question the first time for a domain, and
/// after a warning when the address may not go where it seems to. Nothing is looked up on the network. The links panel
/// and Cmd-click in a pane both open links here, and Cmd-click a file link (file://) and a line of a file (#682) too.
enum LinkOpener {
    /// How wide the address under a question runs before it wraps, and how many lines of it show.
    private static let addressWidth: CGFloat = 300
    private static let addressLines = 4

    /// Opens what was clicked in a pane.
    static func open(_ link: PrintedLink, config: Config, window: NSWindow?) {
        switch link {
        case .address(let address): open(address, config: config, window: window)
        case .place(let place, let file): openFile(file, line: place.line, editor: config.editor, window: window)
        }
    }

    /// Opens address, asking first on window's sheet (or in a window of its own) when the check says to.
    static func open(_ address: String, config: Config, window: NSWindow?) {
        if let url = URL(string: address), url.isFileURL { return openFile(url, line: nil, editor: config.editor, window: window) }
        let check = config.check(address)
        guard check.verdict != .open else {
            browse(address, window: window)
            return
        }
        let alert = NSAlert()
        alert.accessoryView = addressView(address)
        switch check.verdict {
        case .ask:
            alert.messageText = String(localized: "Trust \(check.host)?")
            alert.informativeText = ([String(localized: "This is the first time a link to this domain opens.")] + check.notes)
                .joined(separator: "\n")
            alert.addButton(withTitle: String(localized: "Trust and Open"))
            alert.addButton(withTitle: String(localized: "Open Once"))
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        case .warn:
            alert.alertStyle = .warning
            alert.messageText = String(localized: "This link may go to a different site")
            // An international domain name in both forms: as it reads, and the address the browser goes to.
            let forms = check.unicode.isEmpty ? [] : [String(localized: "Reads as \(check.unicode), goes to \(check.host).")]
            alert.informativeText = ([check.problem] + forms).joined(separator: "\n")
            alert.addButton(withTitle: String(localized: "Don't Open"))
            alert.addButton(withTitle: String(localized: "Open Anyway"))
        default:
            alert.alertStyle = .warning
            alert.messageText = String(localized: "upaa can't open this link")
            alert.informativeText = check.problem
        }
        let releaseEscape: () -> Void = check.verdict == .warn ? alert.pressFirstButtonOnEscape() : {}
        let answer = { (response: NSApplication.ModalResponse) in
            releaseEscape()
            switch (check.verdict, response) {
            case (.ask, .alertFirstButtonReturn):
                // Trusted only once it opened, so a link that did not leaves nothing behind.
                if browse(address, window: window) { trust(check.host, window: window) }
            case (.ask, .alertSecondButtonReturn), (.warn, .alertSecondButtonReturn):
                browse(address, window: window)
            default:
                break
            }
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: answer) } else { answer(alert.runModal()) }
    }

    /// Adds domain to the trusted ones in the config file, whose change reaches the windows.
    static func trust(_ domain: String, window: NSWindow?) {
        save(window) { trusted in trusted.contains(domain) ? trusted : trusted + [domain] }
    }

    /// Takes domains out of the trusted ones in the config file.
    static func distrust(_ domains: [String], window: NSWindow?) {
        save(window) { trusted in trusted.filter { !domains.contains($0) } }
    }

    /// Writes the trusted domains the file has now, changed, back to it, and tells of a failure.
    private static func save(_ window: NSWindow?, _ change: ([String]) -> [String]) {
        do {
            try Config.save(Config.trustedDomainKey, change(Config.load().trustedDomains))
        } catch {
            tell(NSAlert(error: error), window: window)
        }
    }

    /// Hands address to the browser, and tells when macOS did not take it (on macOS 13, one with a host written in
    /// Unicode, which URL does not read).
    @discardableResult
    private static func browse(_ address: String, window: NSWindow?) -> Bool {
        if let url = URL(string: address), NSWorkspace.shared.open(url) { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "upaa couldn't open this link")
        alert.informativeText = String(localized: "macOS didn't take the address.")
        alert.accessoryView = addressView(address)
        tell(alert, window: window)
        return false
    }

    /// Opens a file link on this Mac (#227): a folder in Finder, a file in the editor chosen in Settings, at the line if one
    /// is given (Editor), or else in the Mac's editor for plain text. Never in the file's own app, so that a link a program
    /// printed cannot start one; an app or another package is shown in Finder.
    private static func openFile(_ url: URL, line: Int?, editor: String, window: NSWindow?) {
        let workspace = NSWorkspace.shared
        let fail = { (reason: String) in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "upaa couldn't open this link")
            alert.informativeText = reason
            alert.accessoryView = addressView(url.absoluteString)
            tell(alert, window: window)
        }
        let host = url.host?.lowercased() ?? ""
        guard host.isEmpty || host == "localhost" || firstLabel(host) == firstLabel(thisMac()) else {
            return fail(String(localized: "The file is on another computer."))
        }
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) else {
            return fail(String(localized: "There is no file at this path."))
        }
        if folder.boolValue {
            if workspace.isFilePackage(atPath: url.path) { return workspace.activateFileViewerSelecting([url]) }
            workspace.selectFile(nil, inFileViewerRootedAtPath: url.path)
        } else if !editor.isEmpty, workspace.urlForApplication(withBundleIdentifier: editor) != nil {
            Editor.open(url, line: line, in: editor)
        } else {
            Editor.openAsText(url)
        }
    }

    /// The Mac's name as programs write it in a file link (ls --hyperlink takes gethostname's), which needs no network,
    /// unlike ProcessInfo.hostName.
    private static func thisMac() -> String {
        var name = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        return gethostname(&name, name.count - 1) == 0 ? String(cString: name).lowercased() : ""
    }

    /// A host name up to its first dot, so that the Mac's name matches whatever domain the network adds to it.
    private static func firstLabel(_ host: String) -> Substring {
        host.prefix { $0 != "." }
    }

    /// Shows alert after the question's sheet, which may still be closing.
    private static func tell(_ alert: NSAlert, window: NSWindow?) {
        DispatchQueue.main.async {
            if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
        }
    }

    /// The whole address, in the mono font, under the question.
    private static func addressView(_ address: String) -> NSView {
        let text = NSTextField(wrappingLabelWithString: address)
        text.font = .monospacedSystemFont(ofSize: Chrome.smallText, weight: .regular)
        text.textColor = .secondaryLabelColor
        text.maximumNumberOfLines = addressLines
        text.cell?.truncatesLastVisibleLine = true
        text.preferredMaxLayoutWidth = addressWidth
        text.setFrameSize(NSSize(width: addressWidth, height: text.fittingSize.height))
        return text
    }
}
