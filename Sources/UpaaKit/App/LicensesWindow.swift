import AppKit
import CUpaaCore

/// Licenses (the app menu, after About): upaa's own license and those of the software it ships with, one per row of a
/// sidebar, laid out as Settings is. They are read from LICENSE and THIRD_PARTY_LICENSES.md in the app's Resources, so
/// the window shows the same list as the file kept with the source.
final class LicensesWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    /// One piece of software: its name, version, license and source, and the license's text.
    struct Entry {
        var name: String
        var version = ""
        var license: String
        var source = ""
        var text = ""
    }

    private static let repository = "https://github.com/Matuyuhi/upaa"
    private static let font = NSFont.monospacedSystemFont(ofSize: Chrome.text, weight: .regular)
    /// The licenses' lines are at most this many characters long (a longer one is a paragraph on one line, which wraps),
    /// so the window is wide enough for them to keep their own line breaks.
    private static let columns = 80
    /// Settings' size, widened for the text's columns, its margins and a scroller.
    private static var size: NSSize {
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
        let text = CGFloat(columns) * font.maximumAdvancement.width + 2 * SettingsWindow.margin + scroller
        let width = max(SettingsWindow.size.width, SettingsWindow.sidebarWidth + text)
        return NSSize(width: width, height: SettingsWindow.size.height)
    }

    private let entries: [Entry]
    private let sidebar = NSTableView()
    private let heading = NSTextField(labelWithString: "")
    private let detail = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private let textScroll = NSTextView.scrollableTextView()
    private let source = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private let openButton = NSButton(title: "", target: nil, action: #selector(LicensesWindow.openSource(_:)))

    init() {
        entries = Self.loadEntries()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = String(localized: "Licenses")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: SettingsWindow.controller(makeSidebar()))
        side.canCollapse = false
        side.minimumThickness = SettingsWindow.sidebarWidth
        side.maximumThickness = SettingsWindow.sidebarWidth
        split.addSplitViewItem(side)
        split.addSplitViewItem(NSSplitViewItem(viewController: SettingsWindow.controller(makeDetail())))
        window.contentViewController = split
        window.setContentSize(Self.size)
        select(0)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: The list

    /// upaa first, then THIRD_PARTY_LICENSES.md's entries. A file the bundle lacks, as in a build run outside the .app,
    /// leaves its entries out.
    private static func loadEntries() -> [Entry] {
        func read(_ name: String, _ type: String?) -> String? {
            Bundle.main.url(forResource: name, withExtension: type).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        var entries: [Entry] = []
        if let license = read("LICENSE", nil) {
            // The file's first line names the license ("MIT License").
            let title = license.prefix { $0 != "\n" }
            entries.append(Entry(name: "upaa", version: String(cString: upaa_version()), license: String(title),
                                 source: repository, text: license))
        }
        return entries + thirdParty(read("THIRD_PARTY_LICENSES", "md") ?? "")
    }

    /// The entries of THIRD_PARTY_LICENSES.md. Each "## name (license)" section gives a name and its license, and the
    /// fenced blocks under it the text; the table's row with that name gives the version and the source.
    private static func thirdParty(_ markdown: String) -> [Entry] {
        var entries: [Entry] = []
        var rows: [String: (version: String, source: String)] = [:]
        var fence: Substring?
        var block: [Substring] = []
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            if let open = fence {
                guard line == open else {
                    block.append(line)
                    continue
                }
                fence = nil
                if var entry = entries.popLast() {
                    entry.text += (entry.text.isEmpty ? "" : "\n\n") + block.joined(separator: "\n")
                    entries.append(entry)
                }
            } else if line.hasPrefix("```") {
                fence = line
                block = []
            } else if line.hasPrefix("## ") {
                let title = line.dropFirst(3)
                let open = title.range(of: " (")
                entries.append(Entry(name: String(title[..<(open?.lowerBound ?? title.endIndex)]),
                                     license: open.map { String(title[$0.upperBound...].dropLast()) } ?? ""))
            } else if line.hasPrefix("| ") {
                // | Name | Version | License | Source |
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if cells.count == 4 { rows[cells[0]] = (cells[1], cells[3]) }
            }
        }
        return entries.map { entry in
            var entry = entry
            entry.version = rows[entry.name]?.version ?? ""
            entry.source = rows[entry.name]?.source ?? ""
            return entry
        }
    }

    private func makeSidebar() -> NSView {
        sidebar.addTableColumn(NSTableColumn())
        sidebar.headerView = nil
        sidebar.style = .sourceList
        sidebar.rowHeight = SettingsWindow.sidebarRowHeight
        sidebar.dataSource = self
        sidebar.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = sidebar
        scroll.drawsBackground = false
        return scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let name = NSTextField(labelWithString: entries[row].name)
        name.lineBreakMode = .byTruncatingTail
        // In a stack, as Settings' rows are, so the name sits in the middle of its row.
        return NSStackView(views: [name])
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        select(sidebar.selectedRow)
    }

    private func select(_ row: Int) {
        guard entries.indices.contains(row) else { return }
        let entry = entries[row]
        if sidebar.selectedRow != row { sidebar.selectRowIndexes([row], byExtendingSelection: false) }
        heading.stringValue = entry.name
        detail.stringValue = [entry.version, entry.license].filter { !$0.isEmpty }.joined(separator: " · ")
        if let text = textScroll.documentView as? NSTextView {
            text.string = entry.text
            text.font = Self.font
            text.scroll(.zero)
        }
        source.stringValue = entry.source
        // Some sources are the archive the code was built from, which a browser downloads rather than shows.
        openButton.title = entry.source.hasSuffix(".tar.gz")
            ? String(localized: "Download Source") : String(localized: "Open in Browser")
    }

    // MARK: The page

    /// As Settings: the heading (the name, then its version and license), the license's text under it, and along the
    /// bottom where the source is and a button that opens it.
    private func makeDetail() -> NSView {
        heading.font = .systemFont(ofSize: SettingsWindow.headingSize, weight: .semibold)
        let title = NSStackView(views: [heading, detail])
        title.alignment = .firstBaseline
        title.spacing = SettingsWindow.spacing
        // In a stack of its own, as Settings' heading is, so the line sits in the middle of the heading's height.
        let top = NSStackView(views: [title])
        top.edgeInsets = NSEdgeInsets(top: 0, left: SettingsWindow.margin, bottom: 0, right: SettingsWindow.margin)

        textScroll.drawsBackground = false
        textScroll.autohidesScrollers = true
        if let text = textScroll.documentView as? NSTextView {
            text.isEditable = false
            text.drawsBackground = false
            text.textContainer?.lineFragmentPadding = 0
            text.textContainerInset = NSSize(width: SettingsWindow.margin, height: 0)
        }

        openButton.target = self
        openButton.controlSize = .small
        let footer = NSStackView(views: [source, NSView(), openButton])
        footer.edgeInsets = NSEdgeInsets(top: 0, left: SettingsWindow.margin, bottom: 0, right: SettingsWindow.margin)
        let line = NSBox()
        line.boxType = .separator

        let page = NSStackView(views: [top, textScroll, line, footer])
        page.orientation = .vertical
        page.distribution = .fill
        page.spacing = 0
        textScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        for view in page.arrangedSubviews { view.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true }
        NSLayoutConstraint.activate([
            top.heightAnchor.constraint(equalToConstant: SettingsWindow.headingHeight),
            footer.heightAnchor.constraint(equalToConstant: SettingsWindow.footerHeight),
        ])
        return page
    }

    @objc private func openSource(_ sender: Any?) {
        guard let url = URL(string: source.stringValue), url.scheme == "https" else { return }
        NSWorkspace.shared.open(url)
    }
}
