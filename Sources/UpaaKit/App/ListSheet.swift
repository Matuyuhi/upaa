import AppKit

/// A sheet with a list to open a row of, or several, narrowed by typing: the past Claude Code sessions (PastSessions) and the
/// closed tabs (RecentTabsList). Up and Down pick a row, Return or a double click opens, Escape closes the sheet.
final class ListSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    struct Row {
        /// Where the words typed are looked for.
        let text: String
        /// Makes its view for a column, counted from 0.
        let view: (Int) -> NSView
    }

    private static let size = NSSize(width: 680, height: 420)
    private static let margin: CGFloat = 16
    private static let spacing: CGFloat = 8
    private static let rowHeight: CGFloat = 22
    /// Of the columns before the last, which takes what they leave: enough for how long ago something was, also beside a
    /// scroll bar that always shows.
    private static let columnWidths: [CGFloat] = [290, 160]
    /// The keys that the list takes itself, with Shift for a range, while the search field has the keyboard.
    private static let listKeys: Set<NSEvent.SpecialKey> = [.upArrow, .downArrow, .pageUp, .pageDown, .home, .end]

    private let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered,
                                 defer: true)
    let search = NSSearchField()
    let table: NSTableView = Table()
    let openButton = NSButton(title: String(localized: "Open"), target: nil, action: nil)
    private var rows: [Row] = []
    /// The rows that have every word typed.
    private var shown: [Int] = []
    /// The open button's title with so many rows chosen; nil for a list that opens one.
    private let openTitle: ((Int) -> String)?
    private var onOpen: ([Int]) -> Void = { _ in }
    /// The rows chosen that VoiceOver last heard of, and in which words; nil until the list has its rows.
    private(set) var said: (rows: [Int], words: String)?
    /// The sheet has ended, so its owner can let it go.
    private let onClose: () -> Void

    /// Shows the sheet on window, with no rows yet (fill). The owner keeps it until onClose.
    init(on window: NSWindow, columns: [String], placeholder: String, openTitle: ((Int) -> String)? = nil,
         onClose: @escaping () -> Void) {
        self.openTitle = openTitle
        self.onClose = onClose
        super.init()
        search.placeholderString = placeholder
        for (index, name) in columns.enumerated() {
            let column = NSTableColumn(identifier: .init(String(index)))
            column.title = name
            if Self.columnWidths.indices.contains(index) { column.width = Self.columnWidths[index] }
            table.addTableColumn(column)
        }
        build()
        window.beginSheet(sheet)
    }

    /// Lists the rows; onOpen gets the indexes of those chosen.
    func fill(_ rows: [Row], onOpen: @escaping ([Int]) -> Void) {
        self.rows = rows
        self.onOpen = onOpen
        narrow()
    }

    private func build() {
        // Kept by this object, so a close by AppKit (its window closing first) does not release it again.
        sheet.isReleasedWhenClosed = false
        search.delegate = self

        let several = openTitle != nil
        table.rowHeight = Self.rowHeight
        table.usesAlternatingRowBackgroundColors = !several
        table.allowsMultipleSelection = several
        // A click on a row leaves the keyboard in the search field too.
        table.refusesFirstResponder = true
        // Rows chosen next to each other show as one.
        if several { table.style = .inset }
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
        cancel.keyEquivalent = NSButton.escapeKey
        openButton.target = self
        openButton.action = #selector(open)
        openButton.keyEquivalent = "\r"
        openButton.isEnabled = false
        let hint = Chrome.label(String(localized: "⇧ for a range, ⌘ for one at a time"), size: Chrome.smallText,
                                color: .secondaryLabelColor)
        let buttons = NSStackView(views: (several ? [hint] : []) + [Chrome.spacer(), cancel, openButton])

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

    /// Shows the rows that have every word typed, and picks the first.
    private func narrow() {
        let words = search.stringValue.split(whereSeparator: \.isWhitespace)
        shown = rows.indices.filter { row in words.allSatisfy { rows[row].text.localizedCaseInsensitiveContains($0) } }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        showChosen()
    }

    private var chosen: [Int] { table.selectedRowIndexes.filter(shown.indices.contains).map { shown[$0] } }

    private func showChosen() {
        openButton.isEnabled = !chosen.isEmpty
        if let openTitle { openButton.title = openTitle(chosen.count) }
        sayChosen()
    }

    /// Has VoiceOver say what the keys or the words typed chose, which it does not by itself, as it stays in the search
    /// field: what the row shows, and the open button's title for several. Not what the list opens with, which would talk
    /// over the field's name.
    private func sayChosen() {
        var words: [String]
        if shown.indices.contains(table.selectedRow) {
            let row = rows[shown[table.selectedRow]]
            words = table.tableColumns.indices.flatMap { Self.words(in: row.view($0)) }
            if chosen.count > 1 { words.append(openButton.title) }
        } else {
            words = [shown.isEmpty ? String(localized: "No Matches") : String(localized: "Nothing Selected")]
        }
        let now = words.joined(separator: ", ")
        if let said, said != (chosen, now) {
            NSAccessibility.post(element: sheet, notification: .announcementRequested, userInfo: [
                .announcement: now, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
        said = (chosen, now)
    }

    /// The texts in a view, and the names of its symbols.
    private static func words(in view: NSView) -> [String] {
        if let label = view as? NSTextField { return [label.stringValue] }
        if let name = (view as? NSImageView)?.image?.accessibilityDescription { return [name] }
        return view.subviews.flatMap(words)
    }

    @objc private func open() {
        let chosen = self.chosen
        guard !chosen.isEmpty else { return }
        close()
        onOpen(chosen)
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
        // Its name, not its place, which dragging its heading changes.
        guard let column = tableColumn.flatMap({ Int($0.identifier.rawValue) }) else { return nil }
        let cell = NSTableCellView(), view = rows[shown[row]].view(column)
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        openTitle == nil ? nil : BlueRow()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        showChosen()
    }

    func controlTextDidChange(_ notification: Notification) {
        narrow()
    }

    /// The keys that pick and open stay with the search field, so typing never stops.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // With Option they move in the text, by two commands for one press, which would move twice in the list.
        if let event = NSApp.currentEvent, event.type == .keyDown, let key = event.specialKey, Self.listKeys.contains(key),
           !event.modifierFlags.contains(.option) {
            switch key {
            // The list itself scrolls by a page only while it has the keyboard.
            case .pageUp: table.enclosingScrollView?.pageUp(nil)
            case .pageDown: table.enclosingScrollView?.pageDown(nil)
            default: table.keyDown(with: event)
            }
            return true
        }
        if table.moveSelection(for: selector) { return true }
        switch selector {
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

    /// Cmd-A chooses every row in a list of which several open, also while the search field has the keyboard: type a word,
    /// then take all that has it.
    private final class Table: NSTableView {
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard allowsMultipleSelection, event.charactersIgnoringModifiers == "a",
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
            else { return super.performKeyEquivalent(with: event) }
            selectAll(nil)
            return true
        }
    }
}
