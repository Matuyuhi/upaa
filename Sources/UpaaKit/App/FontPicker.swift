import AppKit

/// A font menu in Settings > Font that is searched (#257, option 1): a click opens a popover with a search field over the
/// menu's families, each in its own face, narrowed by every word typed. Up and Down move, Return or a click picks,
/// Escape closes. It stays a pop-up button, so its items keep the chosen family and its action reports a pick.
final class FontPicker: NSPopUpButton, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSPopoverDelegate {
    /// The popover's width and the rows it shows at once, like the design (#257).
    private static let width: CGFloat = 260
    private static let rowsShown = 10
    private static let rowHeight: CGFloat = 22
    private static let margin: CGFloat = 8
    private static let checkWidth: CGFloat = 14

    private let search = NSSearchField()
    private let table = NSTableView()
    /// How many families match, of all of them.
    private let count = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private var shown: [String] = []
    private var popover: NSPopover?
    /// The click that closed the popover, outside it; on this button it only closes, as a menu's does.
    private var closingClick: Int?

    override func mouseDown(with event: NSEvent) {
        if event.eventNumber != closingClick { showList() }
    }

    /// Space, Return and VoiceOver press the button too.
    override func performClick(_ sender: Any?) {
        showList()
    }

    private func showList() {
        if let popover, popover.isShown { return popover.close() }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = makeList()
        popover.show(relativeTo: bounds, of: self, preferredEdge: isFlipped ? .maxY : .minY)
        popover.contentViewController?.view.window?.makeFirstResponder(search)
        self.popover = popover
        narrow()
    }

    private func makeList() -> NSViewController {
        search.stringValue = ""
        search.placeholderString = String(localized: "Search Fonts")
        search.delegate = self
        if table.tableColumns.isEmpty {
            table.addTableColumn(NSTableColumn(identifier: .init("family")))
            table.headerView = nil
            table.style = .inset
            table.rowHeight = Self.rowHeight
            table.dataSource = self
            table.delegate = self
            table.target = self
            table.action = #selector(clicked)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.heightAnchor.constraint(equalToConstant: Self.rowHeight * CGFloat(Self.rowsShown)).isActive = true

        let stack = NSStackView(views: [search, scroll, count])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.margin
        stack.edgeInsets = NSEdgeInsets(top: Self.margin, left: Self.margin, bottom: Self.margin, right: Self.margin)
        for view in [search, scroll] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
        }
        stack.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        let controller = NSViewController()
        controller.view = stack
        return controller
    }

    /// Shows the families with every word typed, spaces left out so "jetbrainsmono" finds "JetBrains Mono", and marks
    /// the chosen one, or else the first.
    private func narrow() {
        let words = search.stringValue.split(whereSeparator: \.isWhitespace)
        shown = itemTitles.filter { family in
            let name = family.replacingOccurrences(of: " ", with: "")
            return words.allSatisfy { name.localizedCaseInsensitiveContains($0) }
        }
        table.reloadData()
        count.stringValue = String(localized: "\(shown.count) of \(numberOfItems)")
        guard !shown.isEmpty else { return }
        let row = shown.firstIndex(of: titleOfSelectedItem ?? "") ?? 0
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func pick() {
        guard shown.indices.contains(table.selectedRow) else { return }
        selectItem(withTitle: shown[table.selectedRow])
        popover?.close()
        sendAction(action, to: target)
    }

    func popoverWillClose(_ notification: Notification) {
        closingClick = NSApp.currentEvent.flatMap { $0.type == .leftMouseDown ? $0.eventNumber : nil }
    }

    @objc private func clicked() {
        if shown.indices.contains(table.clickedRow) { pick() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        shown.count
    }

    /// A family in its own face, with a check mark by the chosen one, as a menu shows it.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let family = shown[row]
        let label = Chrome.label(family, size: Chrome.largeText)
        label.font = NSFontManager.shared.font(withFamily: family, traits: [], weight: SettingsWindow.regularWeight,
                                               size: Chrome.largeText) ?? label.font
        let check = NSImageView(image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)!)
        check.isHidden = family != titleOfSelectedItem
        check.widthAnchor.constraint(equalToConstant: Self.checkWidth).isActive = true
        // A cell view passes the row's highlight on, so the name and the mark turn white on blue.
        let cell = NSTableCellView()
        cell.textField = label
        cell.imageView = check
        let stack = NSStackView(views: [check, label])
        cell.addSubview(stack)
        stack.pin(to: cell)
        return cell
    }

    /// Blue like a menu's highlight, though the search field, not the list, has the keys.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        Highlight()
    }

    func controlTextDidChange(_ notification: Notification) {
        narrow()
    }

    /// The keys that move and pick stay with the search field, so typing never stops.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if table.moveSelection(for: selector) { return true }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            pick()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            popover?.close()
            return true
        default:
            return false
        }
    }
}

private final class Highlight: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
