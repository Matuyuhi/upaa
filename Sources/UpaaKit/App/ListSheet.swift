import AppKit

/// A sheet with a list to open a row of, or several, narrowed by typing: the past Claude Code sessions (PastSessions) and the
/// closed tabs (RecentTabsList). Up and Down pick a row, Return or a double click opens, Escape closes the sheet. The past
/// sessions are looked for in their conversations too, and those found there are added below the others as they are found
/// (#701). A row that is open in a tab already goes to the tab (#734).
final class ListSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    struct Row {
        /// Where the words typed are looked for.
        let text: String
        /// Makes its view for a column, counted from 0.
        let view: (Int) -> NSView
        /// Where the tab is that it is open in, as a sentence; nil for one not open. An open one is listed only while words
        /// are typed: without any, the list is of what there is to open.
        var tab: String?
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
    /// Beside the buttons: how to choose several, or where the tab of the row chosen is.
    let hint = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private var rows: [Row] = []
    /// What the list shows for the words typed.
    private var lines: [ListLine] = []
    /// Where words are looked for that a row's text does not have; nil for a list that looks only there.
    private var conversations: ConversationSearch?
    /// The heading over the rows found in conversations, how many of the rows were looked through, and whether that is all.
    private var foundHeading: ListHeading?
    private var seen = 0
    var searching: Bool { foundHeading != nil && seen < rows.count }
    let nothing = NothingFound()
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

    /// Lists the rows; onOpen gets the indexes of those chosen. conversations has the rows' own, in the same order.
    func fill(_ rows: [Row], conversations: ConversationSearch? = nil, onOpen: @escaping ([Int]) -> Void) {
        self.rows = rows
        self.conversations = conversations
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
        if several { hint.stringValue = String(localized: "⇧ for a range, ⌘ for one at a time") }
        let buttons = NSStackView(views: [hint, Chrome.spacer(), cancel, openButton])

        let stack = NSStackView(views: [search, scroll, buttons])
        stack.orientation = .vertical
        stack.spacing = Self.spacing
        stack.edgeInsets = NSEdgeInsets(top: Self.margin, left: Self.margin, bottom: Self.margin, right: Self.margin)
        // The list takes the height the field and the buttons leave, and all three the width.
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        for view in [search, scroll, buttons] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
        }
        // Over the list, not in it: a scroll view lays out only its own parts.
        nothing.isHidden = true
        nothing.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(nothing)
        NSLayoutConstraint.activate([
            nothing.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            nothing.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        sheet.contentView = stack
        sheet.setContentSize(Self.size)
        sheet.initialFirstResponder = search
    }

    /// Shows the rows that have every word typed, and picks the first. The conversations of the others are looked through
    /// then, newest first, and nothing is read of them while no word is typed.
    private func narrow() {
        let words = SearchWords(search.stringValue)
        var texts: [Int] = [], others: [Int] = []
        for row in rows.indices where !words.isEmpty || rows[row].tab == nil {
            if words.all(in: rows[row].text) { texts.append(row) } else { others.append(row) }
        }
        lines = texts.map(ListLine.row)
        conversations?.stop()
        foundHeading = nil
        if let conversations, !words.isEmpty {
            if !texts.isEmpty { lines.insert(.heading(ListHeading(String(localized: "Titles and Folders"), count: texts.count)), at: 0) }
            let found = ListHeading(String(localized: "In Conversations"), count: 0)
            lines.append(.heading(found))
            (foundHeading, seen) = (found, texts.count)
            conversations.start(words, in: others) { [weak self] row, place in self?.add(row, place) }
        }
        table.reloadData()
        table.scrollRowToVisible(0)
        chooseFirst()
        settle()
        showChosen()
    }

    /// One more conversation was looked through, and has the words at the place, if any. Its row goes below the others, so
    /// none of them moves, nor what is chosen.
    private func add(_ row: Int, _ place: FoundPlace?) {
        seen += 1
        if let place {
            lines.append(.found(row, place))
            table.insertRows(at: [lines.count - 1], withAnimation: .effectFade)
            if lines.filter({ $0.row != nil }).count == 1 { chooseFirst() }
        }
        settle()
    }

    /// Shows how far the search is, and at its end that nothing was found.
    private func settle() {
        let found = lines.filter { if case .found = $0 { true } else { false } }.count
        foundHeading?.show(count: found, seen: seen, of: rows.count)
        let none = foundHeading != nil && !searching && lines.allSatisfy { $0.row == nil }
        if none {
            lines = []
            table.reloadData()
            showChosen()
        }
        nothing.isHidden = !none
        // The words in place of the rows are on one color.
        table.usesAlternatingRowBackgroundColors = openTitle == nil && !none
    }

    private func chooseFirst() {
        guard let first = lines.firstIndex(where: { $0.row != nil }) else { return table.deselectAll(nil) }
        table.selectRowIndexes([first], byExtendingSelection: false)
    }

    private var chosen: [Int] { table.selectedRowIndexes.filter(lines.indices.contains).compactMap { lines[$0].row } }

    private func showChosen() {
        openButton.isEnabled = !chosen.isEmpty
        if let openTitle {
            openButton.title = openTitle(chosen.count)
        } else {
            let tab = chosen.first.flatMap { rows[$0].tab }
            openButton.title = tab == nil ? String(localized: "Open") : String(localized: "Go to Tab")
            hint.stringValue = tab ?? ""
        }
        sayChosen()
    }

    /// Has VoiceOver say what the keys or the words typed chose, which it does not by itself, as it stays in the search
    /// field: what the row shows, and the open button's title for several. Not what the list opens with, which would talk
    /// over the field's name.
    private func sayChosen() {
        var words: [String]
        if lines.indices.contains(table.selectedRow), let row = lines[table.selectedRow].row {
            words = table.tableColumns.indices.flatMap { Self.words(in: rows[row].view($0)) }
            if case .found(_, let place) = lines[table.selectedRow] { words += Self.words(in: FoundLine(place)).filter { !$0.isEmpty } }
            if let tab = rows[row].tab { words.append(tab) }
            if chosen.count > 1 { words.append(openButton.title) }
        } else if lines.contains(where: { $0.row != nil }) {
            words = [String(localized: "Nothing Selected")]
        } else {
            // Not before every conversation was looked through.
            guard !searching else { return }
            words = [String(localized: "No Matches")]
        }
        let now = words.joined(separator: ", ")
        if let said, said != (chosen, now) {
            NSAccessibility.post(element: sheet, notification: .announcementRequested, userInfo: [
                .announcement: now, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
        said = (chosen, now)
    }

    /// The texts in a view, and the names of its symbols but for those hidden from VoiceOver.
    private static func words(in view: NSView) -> [String] {
        if let label = view as? NSTextField { return [label.stringValue] }
        if let symbol = view as? NSImageView, let name = symbol.image?.accessibilityDescription {
            return symbol.isAccessibilityHidden() ? [] : [name]
        }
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
        if lines.indices.contains(table.clickedRow), lines[table.clickedRow].row != nil { open() }
    }

    @objc private func close() {
        conversations?.stop()
        sheet.sheetParent?.endSheet(sheet)
        onClose()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        lines.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        // Its name, not its place, which dragging its heading changes.
        guard let column = tableColumn.flatMap({ Int($0.identifier.rawValue) }), let index = lines[row].row else { return nil }
        let cell = NSTableCellView(), view = rows[index].view(column)
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(view)
        var middle = view.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        if case .found = lines[row] { middle = view.centerYAnchor.constraint(equalTo: cell.topAnchor, constant: FoundRow.firstLine) }
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            middle,
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let inset = table.frameOfCell(atColumn: 0, row: row).minX
        switch lines[row] {
        case .row: return BlueRow()
        case .found(_, let place): return FoundRow(place, inset: inset)
        case .heading(let heading):
            heading.inset = inset
            return heading
        }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch lines[row] {
        case .row: Self.rowHeight
        case .found: FoundRow.height
        case .heading: ListHeading.height
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        lines[row].row != nil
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
