import AppKit

/// File > Open Past Claude Session (#148): a sheet listing the Claude Code sessions used before, newest first, narrowed
/// by typing. Up and Down pick one, Return or a double click opens it, Escape closes the sheet.
final class PastSessions: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// How many sessions are listed, newest first: each is a transcript read in part.
    private static let limit = 200
    private static let size = NSSize(width: 680, height: 420)
    private static let margin: CGFloat = 16
    private static let spacing: CGFloat = 8
    private static let rowHeight: CGFloat = 22
    private static let widths = (title: CGFloat(360), folder: CGFloat(180))

    private let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered,
                                 defer: true)
    private let search = NSSearchField()
    private let table = NSTableView()
    private let openButton = NSButton(title: String(localized: "Open"), target: nil, action: nil)
    private var all: [ClaudeCode.Past] = []
    private var shown: [ClaudeCode.Past] = []
    private let onOpen: (ClaudeCode.Past) -> Void
    /// The sheet has ended, so its owner can let it go.
    private let onClose: () -> Void

    /// Shows the sheet on window, leaving out the sessions running; onOpen gets the one picked. The owner keeps it until
    /// onClose.
    init(on window: NSWindow, running: Set<String>, onOpen: @escaping (ClaudeCode.Past) -> Void,
         onClose: @escaping () -> Void) {
        self.onOpen = onOpen
        self.onClose = onClose
        super.init()
        build()
        window.beginSheet(sheet)
        // Reading the transcripts takes a moment, off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = ClaudeCode.pastSessions(limit: Self.limit).filter { !running.contains($0.session) }
            DispatchQueue.main.async {
                self?.all = found
                self?.narrow()
            }
        }
    }

    private func build() {
        // Kept by this object, so a close by AppKit (its window closing first) does not release it again.
        sheet.isReleasedWhenClosed = false
        search.placeholderString = String(localized: "Search Titles and Folders")
        search.delegate = self

        let columns: [(String, String, CGFloat)] = [
            ("title", String(localized: "Title"), Self.widths.title),
            ("folder", String(localized: "Folder"), Self.widths.folder),
            ("used", String(localized: "Last Used"), 0),
        ]
        for (id, name, width) in columns {
            let column = NSTableColumn(identifier: .init(id))
            column.title = name
            if width > 0 { column.width = width }
            table.addTableColumn(column)
        }
        table.rowHeight = Self.rowHeight
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openClicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let cancel = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(close))
        cancel.keyEquivalent = "\u{1b}"
        openButton.target = self
        openButton.action = #selector(open)
        openButton.keyEquivalent = "\r"
        openButton.isEnabled = false
        let buttons = NSStackView(views: [NSView(), cancel, openButton])

        let stack = NSStackView(views: [search, scroll, buttons])
        stack.orientation = .vertical
        stack.spacing = Self.spacing
        stack.edgeInsets = NSEdgeInsets(top: Self.margin, left: Self.margin, bottom: Self.margin, right: Self.margin)
        // The list takes the height the field and the buttons leave, and all three the width.
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        for view in [search, scroll, buttons] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
        }
        sheet.contentView = stack
        sheet.setContentSize(Self.size)
        sheet.initialFirstResponder = search
    }

    /// Shows the sessions whose title or folder has every word typed, and picks the first.
    private func narrow() {
        let words = search.stringValue.split(whereSeparator: \.isWhitespace)
        shown = all.filter { past in
            let text = past.title + " " + Chrome.place(past.folder)
            return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        openButton.isEnabled = !shown.isEmpty
    }

    @objc private func open() {
        let row = table.selectedRow
        guard shown.indices.contains(row) else { return }
        let past = shown[row]
        close()
        onOpen(past)
    }

    /// A double click opens the row clicked; one on the header or below the rows opens nothing.
    @objc private func openClicked() {
        if shown.indices.contains(table.clickedRow) { open() }
    }

    @objc private func close() {
        sheet.sheetParent?.endSheet(sheet)
        onClose()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        shown.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let past = shown[row]
        switch tableColumn?.identifier.rawValue {
        case "title":
            let title = past.title.isEmpty ? String(localized: "Untitled") : past.title
            return Chrome.label(title.replacingOccurrences(of: "\n", with: " "), size: Chrome.text)
        case "folder": return Chrome.label(Chrome.place(past.folder), size: Chrome.text, color: .secondaryLabelColor)
        default:
            return Chrome.label(past.used.formatted(.relative(presentation: .named)), size: Chrome.text,
                                color: .secondaryLabelColor)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        openButton.isEnabled = table.selectedRow >= 0
    }

    func controlTextDidChange(_ notification: Notification) {
        narrow()
    }

    /// The keys that pick and open stay with the search field, so typing never stops.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            guard !shown.isEmpty else { return true }
            let step = selector == #selector(NSResponder.moveUp(_:)) ? -1 : 1
            let row = min(max(table.selectedRow + step, 0), shown.count - 1)
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            open()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            close()
            return true
        default:
            return false
        }
    }
}
