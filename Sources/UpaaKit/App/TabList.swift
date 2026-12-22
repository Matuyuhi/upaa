import AppKit

/// The window's sidebar: a list of the tabs, each with its name, a dot while it has news not seen yet (orange while its
/// Claude Code waits for the user, #233; an orange bell for a bell not seen yet, #270), and the directory and program
/// of its focused pane under them (design M5), under a heading with the buttons for a new Claude tab and a new tab, and
/// over the design's row of tools, which opens the AI tools' usage and Settings (#157); with the usage turned off the
/// row is not there, and the rows go down to the card's bottom.
/// All of it sits on a card of the design's glass color, in from the window's edges (option 1 of #188), and the
/// selected row is a gray pill, as the right panel's. A row shows a close button while the pointer is on it, the middle
/// button closes it too, and a row can be dragged up and down to another place, as the tabs along the top can. AppKit's sidebar
/// glass shows what is behind the window, not upaa's gradient, so the sidebar lays the window's ground (the gradient
/// and the card, lined up with the window's) around and under the card.
final class TabList: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    /// A row was picked by the user.
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onMove: ((_ from: Int, _ to: Int) -> Void)?
    /// Fills a row's menu (a right click).
    var onMenu: ((Int, NSMenu) -> Void)?
    private var items: [Item] = []
    /// What the owner showed while a row was being dragged, shown once the drag ends.
    private var pending: (items: [Item], selected: Int)?
    private let table = Table()
    /// Set while the rows are being replaced, so that the new selection is not taken as the user's.
    private var reloading = false
    private let ground: Backdrop
    private var groundPinned = false
    /// The AI tools' usage, which comes up from the row of tools.
    private let usage = UsagePanel(frame: .zero, closable: true)
    /// The row of tools' button for the usage, on while it shows, and its symbol, in the text's color while it is on.
    private var gauge: Clickable!
    private let gaugeSymbol = NSImageView(image: NSImage(systemSymbolName: "gauge.with.dots.needle.33percent",
                                                         accessibilityDescription: String(localized: "Usage"))!)
    /// The usage's height: its rows' while it shows, 0 while it is hidden.
    private var usageHeight: NSLayoutConstraint!
    private(set) var showsUsage = false
    /// Whether the tab list has the usage (usage-panel). Without it the row of tools is not there either, Settings'
    /// button with it, which the menu and Cmd-, still open, and the usage is hidden too.
    var hasUsage = true {
        didSet {
            guard hasUsage != oldValue else { return }
            showTools()
            if !hasUsage, showsUsage { toggleUsage() }
        }
    }
    /// The row of tools, and what ends the usage's section, and so the rows over it: the row of tools' top, or without
    /// it the card's bottom, as far in as the rows are from the card's sides, so that a row does not show past the
    /// card's round corners.
    private let toolsView = NSView()
    private var aboveTools: NSLayoutConstraint!
    private var aboveCardBottom: NSLayoutConstraint!
    /// Whether the heading has the New Claude Tab button (claude).
    var hasClaude = true {
        didSet { claudeButton.isHidden = !hasClaude }
    }
    private let claudeButton = TabList.headingButton("sparkles", String(localized: "New Claude Tab"), String(localized: "New Claude Tab"),
                                             #selector(TabbedWindow.newClaudeTab(_:)))
    /// The most of the tab list's height the usage takes. Rows beyond it scroll.
    private static let usageMaxFraction: CGFloat = 1 / 2
    /// Sizes from the design (M5): the card, its margin from the window's edges and its shadow; a row (7 above and
    /// below its two lines), the space between rows, how far the rows sit in from the card's sides and their text from
    /// the row's edge; the heading over the rows (its height, the space above it, under the window's controls, and
    /// below it, how far it sits in from the card's sides, and its button's square); and the spaces in a row.
    private static let card = (margin: CGFloat(8), radius: CGFloat(16))
    private static let cardShadow = (y: CGFloat(-6), blur: CGFloat(20), alpha: CGFloat(0.1))
    private static let rowHeight: CGFloat = 44
    fileprivate static let rowGap: CGFloat = 2
    private static let rowsInset: CGFloat = 8
    private static let rowPadding: CGFloat = 10
    private static let heading = (height: CGFloat(22), above: CGFloat(6), below: CGFloat(4), inset: CGFloat(14),
                                  button: CGFloat(22))
    /// The space between a row's text and its close button.
    private static let rowInset: CGFloat = 4
    private static let lineSpacing: CGFloat = 1
    /// The row of tools at the bottom (M5): its padding, its square buttons and their symbols, as the design's 16 px
    /// icons. The buttons are spread over the row, each in the middle of an equal part, as in the design.
    private static let tools = (padding: CGFloat(8), button: CGFloat(32), symbol: CGFloat(16))
    /// The design's glass color (A3, 7) over the ground, and the light along the card's top edge (spec).
    private static let glass = NSColor(name: nil) {
        $0.isDark ? NSColor(red: 60 / 255, green: 60 / 255, blue: 67 / 255, alpha: 0.45) : NSColor(white: 1, alpha: 0.5)
    }
    private static let spec = NSColor(name: nil) { NSColor(white: 1, alpha: $0.isDark ? 0.35 : 0.95) }
    /// The card, which the heading, the rows and the tools sit on.
    private let cardView = Fill(TabList.glass, cornerRadius: TabList.card.radius)

    /// config is the config the ground is drawn with, as in the rest of the window.
    init(config: @escaping () -> Config) {
        ground = Backdrop(frame: .zero, config: config)
        super.init(nibName: nil, bundle: nil)
        cardView.edge = Chrome.line
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.cardShadow.y)
        shadow.shadowBlurRadius = Self.cardShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.cardShadow.alpha)
        cardView.shadow = shadow
        let column = NSTableColumn(identifier: .init("tab"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.style = .plain
        table.backgroundColor = .clear
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = NSSize(width: 0, height: Self.rowGap)
        table.allowsEmptySelection = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        // The keyboard stays with the terminal.
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        // The selection follows the moved row, which is not the user picking another tab.
        table.onMove = { [weak self] from, to in
            guard let self else { return }
            self.items.insert(self.items.remove(at: from), at: to)
            self.reloading = true
            self.table.moveRow(at: from, to: to)
            self.reloading = false
            self.showClose()
        }
        table.onMoved = { [weak self] from, to in
            guard let self else { return }
            if from != to { self.onMove?(from, to) }
            if let pending = self.pending { self.show(pending.items, selected: pending.selected) }
            self.showClose()
        }
        table.menu = NSMenu()
        table.menu?.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        // The heading's buttons' actions go up the responder chain to the window's TabbedWindow.
        let heading = NSStackView(views: [
            Chrome.label(String(localized: "Tabs"), size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor), NSView(),
            claudeButton,
            Self.headingButton("plus", String(localized: "New Tab"), String(localized: "New Tab (⌘T)"), #selector(TabbedWindow.newTab(_:))),
        ])
        gauge = Self.tool(gaugeSymbol, String(localized: "Usage"), String(localized: "Usage (⌥⌘J)")) {
            _ = NSApp.sendAction(#selector(TabbedWindow.toggleUsagePanel(_:)), to: nil, from: nil)
        }
        // A toggle, so that VoiceOver says whether the usage shows (#170): it does not read a button's selected state.
        gauge.setAccessibilityRole(.checkBox)
        gauge.setAccessibilitySubrole(.toggle)
        gauge.setAccessibilityValue(false)
        let settingsSymbol = NSImageView(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: String(localized: "Settings"))!)
        let settings = Self.tool(settingsSymbol, String(localized: "Settings"), String(localized: "Settings (⌘,)")) {
            _ = NSApp.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil)
        }
        let row = NSStackView(views: [gauge!, settings].map { button in
            let part = NSView()
            button.translatesAutoresizingMaskIntoConstraints = false
            part.addSubview(button)
            NSLayoutConstraint.activate([
                button.centerXAnchor.constraint(equalTo: part.centerXAnchor),
                button.topAnchor.constraint(equalTo: part.topAnchor),
                button.bottomAnchor.constraint(equalTo: part.bottomAnchor),
                button.widthAnchor.constraint(equalToConstant: Self.tools.button),
                button.heightAnchor.constraint(equalToConstant: Self.tools.button),
            ])
            return part
        })
        row.distribution = .fillEqually
        row.spacing = 0
        let toolsLine = Fill(Chrome.line)
        for part in [toolsLine, row] {
            part.translatesAutoresizingMaskIntoConstraints = false
            toolsView.addSubview(part)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        let view = NSView(frame: NSRect(x: 0, y: 0, width: Chrome.tabPanelWidth, height: Chrome.startSize.height))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        // The usage shares the sidebar's glass under a line, as the design's row of tools does (M5): glass is not laid
        // on the sidebar's glass. Its view clips, so the line goes with it as it slides down behind the tools.
        let section = NSView()
        section.wantsLayer = true
        section.layer?.masksToBounds = true
        let line = Fill(Chrome.line)
        for part in [line, usage] {
            part.translatesAutoresizingMaskIntoConstraints = false
            section.addSubview(part)
        }
        let spec = Fill(Self.spec)
        for subview in [ground, cardView, spec, heading, scroll, section, toolsView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        // Below the required, so that the most it takes wins in a short window.
        usageHeight = section.heightAnchor.constraint(equalToConstant: 0)
        usageHeight.priority = .defaultHigh
        usage.onResize = { [weak self] height in self?.fitUsage(height) }
        // The safe area keeps the heading below the traffic lights and the toolbar.
        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.card.margin),
            cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.card.margin),
            cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cardView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.card.margin),
            spec.topAnchor.constraint(equalTo: cardView.topAnchor),
            spec.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: Self.card.radius),
            spec.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -Self.card.radius),
            spec.heightAnchor.constraint(equalToConstant: Chrome.lineWidth),
            heading.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Self.heading.above),
            heading.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: Self.heading.inset),
            heading.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -Self.heading.inset),
            heading.heightAnchor.constraint(equalToConstant: Self.heading.height),
            scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: Self.heading.below),
            scroll.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: Self.rowsInset),
            scroll.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -Self.rowsInset),
            scroll.bottomAnchor.constraint(equalTo: section.topAnchor),
            section.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            section.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            toolsView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            toolsView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            toolsView.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            toolsLine.topAnchor.constraint(equalTo: toolsView.topAnchor),
            toolsLine.leadingAnchor.constraint(equalTo: toolsView.leadingAnchor),
            toolsLine.trailingAnchor.constraint(equalTo: toolsView.trailingAnchor),
            toolsLine.heightAnchor.constraint(equalToConstant: Chrome.lineWidth),
            row.topAnchor.constraint(equalTo: toolsLine.bottomAnchor, constant: Self.tools.padding),
            row.bottomAnchor.constraint(equalTo: toolsView.bottomAnchor, constant: -Self.tools.padding),
            row.leadingAnchor.constraint(equalTo: toolsView.leadingAnchor, constant: Self.tools.padding),
            row.trailingAnchor.constraint(equalTo: toolsView.trailingAnchor, constant: -Self.tools.padding),
            usageHeight,
            section.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: Self.usageMaxFraction),
            line.topAnchor.constraint(equalTo: section.topAnchor),
            line.leadingAnchor.constraint(equalTo: section.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: section.trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: Chrome.lineWidth),
            usage.topAnchor.constraint(equalTo: line.bottomAnchor),
            usage.leadingAnchor.constraint(equalTo: section.leadingAnchor, constant: Chrome.sideInset),
            usage.trailingAnchor.constraint(equalTo: section.trailingAnchor, constant: -Chrome.sideInset),
            usage.bottomAnchor.constraint(equalTo: section.bottomAnchor),
        ])
        aboveTools = section.bottomAnchor.constraint(equalTo: toolsView.topAnchor)
        aboveCardBottom = section.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -Self.rowsInset)
        showTools()
        self.view = view
    }

    /// Shows the row of tools with the usage, and ends the rows at it, or at the card's bottom without it. The usage's
    /// section goes with the row: its line is there while the usage is hidden, on the row of tools' own.
    private func showTools() {
        guard aboveTools != nil else { return }
        toolsView.isHidden = !hasUsage
        usage.superview?.isHidden = !hasUsage
        NSLayoutConstraint.deactivate([hasUsage ? aboveCardBottom : aboveTools])
        NSLayoutConstraint.activate([hasUsage ? aboveTools : aboveCardBottom])
    }

    /// A borderless button of the heading, whose action goes up the responder chain.
    private static func headingButton(_ symbol: String, _ name: String, _ tip: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!, target: nil, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = tip
        button.widthAnchor.constraint(equalToConstant: heading.button).isActive = true
        button.heightAnchor.constraint(equalToConstant: heading.button).isActive = true
        return button
    }

    /// A square button of the row of tools, its symbol in the middle.
    private static func tool(_ symbol: NSImageView, _ name: String, _ tip: String, onClick: @escaping () -> Void) -> Clickable {
        symbol.contentTintColor = .secondaryLabelColor
        symbol.symbolConfiguration = .init(pointSize: tools.symbol, weight: .regular)
        let inset = (tools.button - symbol.intrinsicContentSize.width) / 2
        let vertical = (tools.button - symbol.intrinsicContentSize.height) / 2
        let button = Clickable(cornerRadius: Chrome.rowRadius, selected: false, [symbol],
                               padding: NSEdgeInsets(top: vertical, left: inset, bottom: vertical, right: inset))
        button.toolTip = tip
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.button)
        button.setAccessibilityLabel(name)
        button.onClick = onClick
        return button
    }

    /// Slides the usage up from the row of tools, or back down.
    func toggleUsage() {
        showsUsage.toggle()
        gauge.isOn = showsUsage
        gauge.setAccessibilityValue(showsUsage)
        // VoiceOver reads the new value only when told it changed.
        NSAccessibility.post(element: gauge!, notification: .valueChanged)
        gaugeSymbol.contentTintColor = showsUsage ? .labelColor : .secondaryLabelColor
        fitUsage(usage.contentHeight)
    }

    /// Slides the usage to its rows' height and its line while it shows, as they change, or to 0 while it is hidden.
    private func fitUsage(_ height: CGFloat) {
        let target = showsUsage ? height + Chrome.lineWidth : 0
        guard usageHeight.constant != target else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            usageHeight.animator().constant = target
        }
    }

    /// Shows the last read of the usage, and reads it again when due, while it shows.
    func readUsage() {
        if showsUsage { usage.refresh() }
    }

    /// The ground covers the window's content, so that its gradient lines up with the one beside the sidebar.
    override func viewWillAppear() {
        super.viewWillAppear()
        guard !groundPinned, let content = view.window?.contentView else { return }
        groundPinned = true
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            ground.topAnchor.constraint(equalTo: content.topAnchor),
            ground.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    /// The second line is lead and then detail. When the row is too narrow, detail is shortened in the middle first,
    /// so what Claude Code is doing still shows beside a long folder (#235), and lead only in the narrowest list. dot is what the row's dot says to VoiceOver,
    /// nil without a dot; waiting makes it orange, for a Claude Code that waits for the user (#233), and bell, short of
    /// that, an orange bell, for a bell not seen yet (#270). colors are the name's color and the row's tint (#302).
    /// notice is a program's notification not seen yet, which takes the second line, and progress how far along a
    /// program in the tab says it is, a line along the row's bottom (#314).
    struct Item: Equatable {
        var title: String
        var lead: String
        var detail: String
        var dot: String?
        var waiting: Bool
        var bell: Bool
        var colors: TabColors
        var notice: String?
        var progress: TerminalSession.Progress?
        /// It opens a Claude Code session from last time when its turn comes (#382): faded, with a spinner after
        /// its name.
        var opening = false
    }

    /// While a row is being dragged, the rows stay as the drag left them, and the last ones shown come once it ends.
    func show(_ items: [Item], selected: Int) {
        guard !table.dragging else { return pending = (items, selected) }
        pending = nil
        reloading = true
        // Rows rebuilt under the pointer would lose its hover, and rebuilding the rows took most of what a title change
        // cost (Claude Code changes its title as it works), so only the rows that changed are rebuilt, and one whose
        // name or progress alone changed keeps its views; all of them only when rows come or go.
        let shown = self.items
        self.items = items
        if items.count != shown.count { table.reloadData() }
        for row in items.indices where items.count == shown.count && items[row] != shown[row] {
            var renamed = shown[row]
            renamed.title = items[row].title
            renamed.progress = items[row].progress
            if renamed == items[row], let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? Row {
                cell.textField?.stringValue = items[row].title
                cell.progress.progress = items[row].progress
            } else {
                table.reloadData(forRowIndexes: [row], columnIndexes: [0])
                (table.rowView(atRow: row, makeIfNecessary: false) as? PillRow)?.tint = items[row].colors.background
            }
        }
        if table.selectedRow != selected || "AN".contains(P.v) { table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false) }
        reloading = false
    }

    /// Shows the close button on the row under the pointer only. A row's own tracking sees the pointer move, not rows
    /// moving under it, so a drag and its drop left the button on the row it was on before (#191).
    private func showClose() {
        guard let window = view.window else { return }
        let under = table.row(at: table.convert(window.mouseLocationOutsideOfEventStream, from: nil))
        table.enumerateAvailableRowViews { rowView, row in
            (rowView.view(atColumn: 0) as? Row)?.close.isHidden = row != under
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = PillRow()
        rowView.tint = items[row].colors.background
        return rowView
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let title = Chrome.label(item.title, size: Chrome.largeText, color: item.colors.text?.textColor ?? .labelColor)
        let line = NSStackView(views: [title])
        line.spacing = Chrome.dotGap
        if let description = item.dot {
            let bell = item.bell && !item.waiting
            let dot = NSImageView(image: NSImage(systemSymbolName: bell ? "bell.fill" : "circle.fill",
                                                 accessibilityDescription: description)!)
            dot.symbolConfiguration = .init(pointSize: bell ? Chrome.bellSize : Chrome.dotSize, weight: .regular)
            dot.contentTintColor = item.waiting || bell ? Chrome.warning : .controlAccentColor
            line.addArrangedSubview(dot)
        }
        if item.opening {
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .mini
            spinner.isDisplayedWhenStopped = false
            spinner.startAnimation(nil)
            line.addArrangedSubview(spinner)
        }
        // A program's notification takes the line, in the name's kind of text, until the tab is seen (#314).
        let notice = item.notice.map { Chrome.label($0, size: Chrome.smallText) }
        notice?.lineBreakMode = .byTruncatingTail
        let second = NSStackView(views: notice.map { [$0] } ?? [item.lead, item.detail].filter { !$0.isEmpty }.map {
            Chrome.label($0, size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
        })
        second.spacing = 0
        if notice == nil, !item.lead.isEmpty {
            second.arrangedSubviews[0].setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }
        let stack = NSStackView(views: [line, second])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.lineSpacing
        if item.opening { stack.alphaValue = Chrome.openingTabAlpha }
        let cell = Row()
        cell.textField = title
        cell.onClose = { [weak self, weak cell] in
            guard let self, let cell else { return }
            let row = self.table.row(for: cell)
            if row >= 0 { self.onClose?(row) }
        }
        cell.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.progress.progress = item.progress
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.rowPadding),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.close.leadingAnchor, constant: -Self.rowInset),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            // Along the pill's bottom edge, between its corners.
            cell.progress.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.rowPadding),
            cell.progress.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -Self.rowPadding),
            cell.progress.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
            cell.progress.heightAnchor.constraint(equalToConstant: Chrome.progressHeight),
        ])
        return cell
    }

    /// The menu is made each time for the row clicked.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if table.clickedRow >= 0 { onMenu?(table.clickedRow, menu) }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !reloading, table.selectedRow >= 0 else { return }
        onSelect?(table.selectedRow)
    }
}

/// The tab list's table, which moves a row held down and dragged among the others as the pointer goes: the held row
/// lifts and follows the pointer up and down, inside the list, the table animates the others out of its way where its
/// middle is, and it settles into the place left for it, as a tab along the top does (#46). A click selects the row at
/// once, as the table's own does. AppKit's own row dragging is not used: its picture of the row jumped away from the
/// pointer as the drag started.
private final class Table: NSTableView {
    /// The held row has moved to another place; the table and its rows are to follow.
    var onMove: ((_ from: Int, _ to: Int) -> Void)?
    /// A row that was dragged has settled, in the same place or another.
    var onMoved: ((_ from: Int, _ to: Int) -> Void)?
    /// The row held down: where it was and is, and the pointer's height in the window when it was pressed.
    private var held: (from: Int, row: Int, start: CGFloat)?
    /// The held row's picture over the list, from the drag's start until it has settled: the row it stands for, hidden
    /// meanwhile, and how far above the picture's bottom the pointer holds it.
    private var lifted: (view: NSView, row: NSTableRowView, grab: CGFloat)?
    var dragging: Bool { lifted != nil }

    /// The lifted row's pill, opaque so that the rows it passes over do not show through it, and its shadow.
    private static let liftedColor = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 66 / 255, green: 66 / 255, blue: 74 / 255, alpha: 1)
            : NSColor(srgbRed: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 1)
    }
    private static let liftedShadow = (y: CGFloat(-3), blur: CGFloat(8), alpha: CGFloat(0.25))

    override func mouseDown(with event: NSEvent) {
        // A press while the last row dragged still settles is not taken.
        guard lifted == nil else { return }
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return super.mouseDown(with: event) }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        held = (row, row, event.locationInWindow.y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let hold = held, lifted != nil || abs(event.locationInWindow.y - hold.start) > Chrome.dragDistance else { return }
        if lifted == nil { lift(hold.row, at: event.locationInWindow) }
        follow(event.locationInWindow)
    }

    /// The list scrolled under the picture, so the picture's place among the rows is found again (#331).
    @objc private func scrolled() {
        if let window { follow(window.mouseLocationOutsideOfEventStream) }
    }

    /// The picture goes to the pointer, a point in the window, and the other rows make room for it there.
    private func follow(_ point: NSPoint) {
        guard let hold = held, let lifted, let host = lifted.view.superview, let scroll = enclosingScrollView else { return }
        // The picture stays in the list: among the rows, and in what of them shows.
        let list = host.convert(bounds, from: self).intersection(scroll.frame).insetBy(dx: 0, dy: TabList.rowGap / 2)
        let y = host.convert(point, from: nil).y - lifted.grab
        lifted.view.frame.origin.y = min(max(list.minY, y), list.maxY - lifted.view.frame.height)
        // The others make room where the picture's middle is, as the tabs along the top do.
        let middle = convert(lifted.view.frame, from: host).midY
        let place = (0..<numberOfRows).filter { $0 != hold.row && rect(ofRow: $0).midY < middle }.count
        guard place != hold.row else { return }
        held?.row = place
        // The table's own row animation is longer, and lagged behind the pointer; this is the one the tabs along the
        // top slide with.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            onMove?(hold.row, place)
        }
    }

    /// Lifts the row over the list: its picture on an opaque pill with a shadow, and the row itself hidden. The
    /// picture goes in the view around the list, where the list's clipping does not cut its shadow.
    private func lift(_ row: Int, at point: NSPoint) {
        guard let rowView = rowView(atRow: row, makeIfNecessary: false), let host = enclosingScrollView?.superview,
              let picture = rowView.bitmapImageRepForCachingDisplay(in: rowView.bounds) else { return }
        rowView.cacheDisplay(in: rowView.bounds, to: picture)
        let image = NSImage(size: rowView.bounds.size)
        image.addRepresentation(picture)
        let pill = Fill(Self.liftedColor, cornerRadius: PillRow.radius)
        pill.edge = Chrome.line
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.liftedShadow.y)
        shadow.shadowBlurRadius = Self.liftedShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.liftedShadow.alpha)
        pill.shadow = shadow
        // The row's view takes the space between rows too; the pill does not.
        pill.frame = host.convert(rowView.frame.insetBy(dx: 0, dy: TabList.rowGap / 2), from: self)
        let name = NSImageView(image: image)
        name.frame = pill.bounds.insetBy(dx: 0, dy: -TabList.rowGap / 2)
        pill.addSubview(name)
        host.addSubview(pill)
        rowView.alphaValue = 0
        lifted = (pill, rowView, host.convert(point, from: nil).y - pill.frame.minY)
        // Two fingers scroll the list while the row is held too.
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
                                                   object: clip)
        }
    }

    /// The picture slides into the place the rows left for it, and the row shows again in its stead.
    override func mouseUp(with event: NSEvent) {
        guard let hold = held else { return super.mouseUp(with: event) }
        held = nil
        guard let lifted, let host = lifted.view.superview else { return }
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        let place = host.convert(rect(ofRow: hold.row).insetBy(dx: 0, dy: TabList.rowGap / 2), from: self)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            lifted.view.animator().frame = place
        }) { [weak self] in
            lifted.view.removeFromSuperview()
            lifted.row.alphaValue = 1
            self?.lifted = nil
            self?.onMoved?(hold.from, hold.row)
        }
    }
}

/// A tab's row, with a close button at its right while the pointer is on it, and a program's progress along its bottom.
private final class Row: NSTableCellView {
    let close = NSButton()
    let progress = ProgressLine()
    var onClose: (() -> Void)?
    private static let closeInset: CGFloat = 4

    init() {
        super.init(frame: .zero)
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: String(localized: "Close"))?
            .withSymbolConfiguration(.init(pointSize: Chrome.closeSymbolSize, weight: .semibold))
        close.isBordered = false
        close.isHidden = true
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = String(localized: "Close Tab")
        close.target = self
        close.action = #selector(closeTab)
        close.translatesAutoresizingMaskIntoConstraints = false
        addSubview(close)
        progress.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progress)
        NSLayoutConstraint.activate([
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.closeInset),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: Chrome.closeSize),
            close.heightAnchor.constraint(equalToConstant: Chrome.closeSize),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func mouseEntered(with event: NSEvent) { close.isHidden = false }

    override func mouseExited(with event: NSEvent) { close.isHidden = true }

    override func otherMouseUp(with event: NSEvent) { onClose?() }

    @objc private func closeTab() { onClose?() }
}

/// A tab's row as the design draws it: the selected one in a gray pill with its name in semibold, its text in the
/// label's colors, as in a list that does not have the keyboard. A row with a background color (#302) is a pill of
/// its tint, a little stronger in the gray pill's place.
private final class PillRow: GrayRow {
    /// The pill's corner (M5).
    static let radius: CGFloat = 10

    var tint: TabColor? {
        didSet { needsDisplay = true }
    }

    override var isSelected: Bool {
        didSet { weigh() }
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        weigh()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if let tint, !isSelected { fillPill(tint.tint(selected: false)) }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        fillPill(tint?.tint(selected: true) ?? Chrome.pill)
    }

    private func fillPill(_ color: NSColor) {
        color.setFill()
        // The row's view takes the space between rows too, which stays clear.
        let pill = bounds.insetBy(dx: 0, dy: TabList.rowGap / 2)
        NSBezierPath(roundedRect: pill, xRadius: Self.radius, yRadius: Self.radius).fill()
    }

    private func weigh() {
        guard let title = (subviews.first as? NSTableCellView)?.textField else { return }
        title.font = .systemFont(ofSize: Chrome.largeText, weight: isSelected ? .semibold : .regular)
    }
}
