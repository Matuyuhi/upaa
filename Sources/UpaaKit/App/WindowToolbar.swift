import AppKit

/// A window's toolbar. After the tab list's edge it has the header, or while the tabs are along the top, the tabs with the new
/// tab button. The buttons for an update and for the tabs from last time follow, each in a capsule of its own, apart from the
/// buttons at the end: the usage's, while the tabs are along the top, those that act on the panes, and the right panel's.
final class WindowToolbar: NSObject, NSToolbarDelegate {
    static let tabsEdge = NSToolbarItem.Identifier("tabsEdge")
    static let tabsItem = NSToolbarItem.Identifier("tabs")
    static let headerItem = NSToolbarItem.Identifier("header")
    static let newTabButton = NSToolbarItem.Identifier("newTab")
    static let splitRight = NSToolbarItem.Identifier("splitRight")
    static let splitDown = NSToolbarItem.Identifier("splitDown")
    static let findButton = NSToolbarItem.Identifier("find")
    static let panelEdge = NSToolbarItem.Identifier("panelEdge")
    static let panelButton = NSToolbarItem.Identifier("panel")
    static let panelSwitch = NSToolbarItem.Identifier("panelSwitch")
    static let updateButton = NSToolbarItem.Identifier("update")
    static let lastTabsButton = NSToolbarItem.Identifier("lastTabs")
    static let usageButton = NSToolbarItem.Identifier("usage")

    /// The buttons' widths, which the toolbar does not give (#290): as their accessibility frames have them on macOS 27, the
    /// update, new tab and usage buttons' as the last sessions'. The toolbar moves its buttons into its overflow menu rather
    /// than narrow the header or the tabs along the top, so those are given the room the buttons leave (fit).
    private static let buttonWidths: [NSToolbarItem.Identifier: CGFloat] = [
        splitRight: 40, splitDown: 39, findButton: 42, panelSwitch: 53, panelButton: 44, updateButton: 40, lastTabsButton: 40,
        newTabButton: 40, usageButton: 40,
    ]
    /// The buttons whose tips have a key: what each is called, and the command that the key is bound to.
    private static let commands: [NSToolbarItem.Identifier: (name: String, action: String)] = [
        splitRight: (String(localized: "Split Right"), "new_split:right"),
        splitDown: (String(localized: "Split Down"), "new_split:down"),
        findButton: (String(localized: "Find"), "start_search"), newTabButton: (String(localized: "New Tab"), "new_tab"),
        usageButton: (String(localized: "Usage"), "toggle_usage_panel"),
    ]
    /// What of the terminal's column the header leaves to the toolbar besides the buttons (#183): its margins, and
    /// more than the 8 points it wants between the header and the buttons; the window's own title left 15 in the CI
    /// shots, and this leaves 22.
    private static let headerMargin: CGFloat = 34
    /// What of the terminal's column the tabs along the top leave besides the buttons (#293): the traffic lights before
    /// them and the toolbar's margins, which came to 100 in the CI shots (a strip any wider sent buttons into the
    /// overflow menu), and 8 more, so that the tabs' capsule stays 15 from the buttons, as the window's own title did.
    private static let tabsMargin: CGFloat = 108

    /// The tabs while the tab list is hidden.
    let tabStrip = TabStrip()
    /// The selected tab's name, place and branch, while the tabs are in the tab list.
    let header = Header()
    /// The usage, while the tabs are along the top.
    let usage = UsagePopover()

    private let window: NSWindow
    /// The tab list, the terminal and the right panel.
    private let columns: NSSplitViewController
    private let panel: SidePanel
    private let config: () -> Config
    /// Does what the buttons say.
    private weak var target: TabbedWindow?
    /// The window has none until install.
    private var bar: NSToolbar? { window.toolbar }
    private var tabsOnTop: Bool { columns.splitViewItems[0].isCollapsed }

    /// The newer version, if there is one, whose notice the button opens, until Later.
    var update = UpdateState(canInstall: false) {
        didSet {
            rename(Self.updateButton, updateName)
            if update.noticed != oldValue.noticed { show(Self.updateButton, update.noticed != nil) }
        }
    }
    private var updateName: String {
        update.installing ? String(localized: "Updating…")
            : update.needsOnlyRestart ? String(localized: "Restart to Update") : String(localized: "Update Available")
    }
    /// How many tabs the last quit left to open again (#147, #422). There is a button that opens them while there are any.
    var lastTabs = 0 {
        didSet {
            guard lastTabs != oldValue else { return }
            show(Self.lastTabsButton, lastTabs > 0)
            rename(Self.lastTabsButton, lastTabsName)
        }
    }
    private var lastTabsName: String { String(localized: "Reopen Tabs from Last Time (\(lastTabs))") }

    init(window: NSWindow, columns: NSSplitViewController, panel: SidePanel, config: @escaping () -> Config) {
        self.window = window
        self.columns = columns
        self.panel = panel
        self.config = config
    }

    /// Puts it in the window.
    func install(for target: TabbedWindow) {
        self.target = target
        // AppKit puts the items that come and go in one toolbar into the others with its identifier too, at the same places,
        // where other windows have other buttons (#803).
        let toolbar = NSToolbar(identifier: UUID().uuidString)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
    }

    // MARK: Items

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.tabsEdge, Self.headerItem, .flexibleSpace, Self.splitRight, Self.splitDown, Self.findButton, Self.panelEdge,
         Self.panelSwitch, Self.panelButton]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [Self.tabsItem, Self.newTabButton, Self.updateButton, Self.lastTabsButton,
                                                  Self.usageButton]
    }

    /// The two edges follow the dividers, so the header starts at the tab list's edge and the panel button sits over
    /// the right panel when it shows.
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case Self.tabsEdge:
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: columns.splitView, dividerIndex: 0)
        case Self.panelEdge:
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: columns.splitView, dividerIndex: 1)
        case Self.splitRight:
            return button(identifier, "rectangle.split.2x1", tip(of: identifier),
                          #selector(TabbedWindow.splitRight(_:)))
        case Self.splitDown:
            return button(identifier, "rectangle.split.1x2", tip(of: identifier),
                          #selector(TabbedWindow.splitDown(_:)))
        case Self.findButton:
            return button(identifier, "magnifyingglass", tip(of: identifier), #selector(TabbedWindow.showFindBar(_:)))
        case Self.panelButton:
            return button(identifier, "sidebar.right", String(localized: "Show or Hide Right Panel"),
                          #selector(TabbedWindow.togglePanel(_:)))
        case Self.panelSwitch: return makePanelSwitch()
        case Self.updateButton:
            return button(identifier, "arrow.down.circle", updateName, #selector(TabbedWindow.showUpdate(_:)))
        case Self.lastTabsButton:
            // Its action goes to the app, which keeps the tabs; the window pressed is the key one.
            let item = button(identifier, "arrow.counterclockwise.circle", lastTabsName,
                              #selector(AppDelegate.reopenLastTabs(_:)))
            item.target = nil
            return item
        case Self.newTabButton:
            return button(identifier, "plus", tip(of: identifier), #selector(TabbedWindow.newTab(_:)))
        case Self.usageButton:
            return button(identifier, "gauge.with.dots.needle.33percent", tip(of: identifier),
                          #selector(TabbedWindow.toggleUsagePanel(_:)))
        case Self.tabsItem:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = tabStrip
            item.label = String(localized: "Tabs")
            return item
        case Self.headerItem:
            // Text on no glass of its own, as the title it replaces.
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = header
            item.isBordered = false
            return item
        default: return nil
        }
    }

    private func button(_ identifier: NSToolbarItem.Identifier, _ symbol: String, _ name: String, _ action: Selector)
        -> NSToolbarItem
    {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
        item.label = name
        item.toolTip = name
        item.isBordered = true
        item.target = target
        item.action = action
        return item
    }

    /// The changes and the links, one group in one glass capsule; the shown view's is selected (design A3, section 4), and
    /// the two fold into one while the panel is hidden, with a menu, so the buttons' shape tells whether the panel shows.
    private func makePanelSwitch() -> NSToolbarItemGroup {
        let names = panelTips
        let images = zip(["plus.forwardslash.minus", "link"], names).map {
            NSImage(systemSymbolName: $0, accessibilityDescription: $1) ?? NSImage()
        }
        let item = NSToolbarItemGroup(itemIdentifier: Self.panelSwitch, images: images, selectionMode: .selectOne, labels: names,
                                      target: target, action: #selector(TabbedWindow.switchPanel(_:)))
        for (sub, name) in zip(item.subitems, names) { sub.toolTip = name }
        item.controlRepresentation = panel.isOpen ? .expanded : .collapsed
        item.selectedIndex = panelSwitchIndex
        return item
    }

    private func tip(of button: NSToolbarItem.Identifier) -> String {
        Self.commands[button].map { config().tip($0.name, for: $0.action) } ?? ""
    }

    /// Those of the changes' and the links' button.
    private var panelTips: [String] {
        let config = config()
        return [config.tip(String(localized: "Changes Panel"), for: "toggle_changes_panel"),
                config.tip(String(localized: "Links Panel"), for: "toggle_links_panel")]
    }

    /// The shown view's button, or with the panel hidden the one that opens it, which the folded button shows.
    private var panelSwitchIndex: Int { panel.showsLinks ? 1 : 0 }

    // MARK: What it shows

    private func index(of identifier: NSToolbarItem.Identifier) -> Int? {
        bar?.items.firstIndex { $0.itemIdentifier == identifier }
    }

    private func remove(_ identifier: NSToolbarItem.Identifier) {
        if let index = index(of: identifier) { bar?.removeItem(at: index) }
    }

    /// The buttons' tips name the keys that the config binds now.
    func showKeys() {
        for button in Self.commands.keys { rename(button, tip(of: button)) }
        let panels = bar?.items.first { $0.itemIdentifier == Self.panelSwitch } as? NSToolbarItemGroup
        for (item, tip) in zip(panels?.subitems ?? [], panelTips) { rename(item, tip) }
    }

    private func rename(_ button: NSToolbarItem.Identifier, _ name: String) {
        rename(bar?.items.first { $0.itemIdentifier == button }, name)
    }

    private func rename(_ item: NSToolbarItem?, _ name: String) {
        item?.label = name
        item?.toolTip = name
        item?.image?.accessibilityDescription = name
    }

    /// Puts a button of its own after the header, or takes it out.
    private func show(_ button: NSToolbarItem.Identifier, _ shown: Bool) {
        guard let space = index(of: .flexibleSpace) else { return }
        put(button, shown, at: space)
        fit()
    }

    /// Puts the item in at the index if it is not there, or takes it out, and returns where the item to follow it goes.
    @discardableResult
    private func put(_ identifier: NSToolbarItem.Identifier, _ shown: Bool, at index: Int) -> Int {
        if let at = self.index(of: identifier) {
            if shown { return at + 1 }
            bar?.removeItem(at: at)
            return at < index ? index - 1 : index
        }
        guard shown else { return index }
        bar?.insertItem(withItemIdentifier: identifier, at: index)
        return index + 1
    }

    /// The usage's button, after the flexible space, while the tabs are along the top.
    private func showUsageButton(_ shown: Bool) {
        guard let space = index(of: .flexibleSpace) else { return }
        put(Self.usageButton, shown, at: space + 1)
    }

    /// Selects the shown view's button, and folds or unfolds the two as the panel opens or closes, its divider dragged shut
    /// too. A group whose representation changes in place draws its buttons over each other, so it is put in again.
    func showPanelSwitch() {
        guard let bar, let index = index(of: Self.panelSwitch),
              let item = bar.items[index] as? NSToolbarItemGroup else { return }
        guard item.controlRepresentation == (panel.isOpen ? .expanded : .collapsed) else {
            bar.removeItem(at: index)
            return bar.insertItem(withItemIdentifier: Self.panelSwitch, at: index)
        }
        item.selectedIndex = panelSwitchIndex
    }

    /// Takes out the buttons of the views the config turns off (changes-panel, links-panel, usage-panel), and puts back those
    /// of the ones it turns on.
    func follow(_ config: Config) {
        if !config.usagePanel { usage.close() }
        guard let bar, let find = index(of: Self.findButton) else { return }
        let count = bar.items.count
        let either = config.changesPanel || config.linksPanel
        var at = find + 1
        for (identifier, shown) in [(Self.panelEdge, either), (Self.panelSwitch, config.changesPanel && config.linksPanel),
                                    (Self.panelButton, either)] {
            at = put(identifier, shown, at: at)
        }
        showUsageButton(config.usagePanel && index(of: Self.tabsItem) != nil)
        if bar.items.count != count { fit() }
    }

    /// Shows the usage under its button, or closes it.
    func toggleUsage() {
        usage.toggle(under: bar?.items.first { $0.itemIdentifier == Self.usageButton }, in: window)
    }

    /// With the tab list hidden (Cmd-B, or its divider dragged to the edge), the tabs and the new tab button go in beside
    /// the traffic lights, in place of the header, the tabs widening from nothing; shown again, they fade out and go back.
    func placeTabs() {
        let shown = index(of: Self.tabsItem) != nil
        if tabsOnTop, !shown {
            // The usage goes in too, at the start of the buttons that the tab list had no room for.
            showUsageButton(config().usagePanel)
            // The tabs take the header's place.
            remove(Self.headerItem)
            bar?.insertItem(withItemIdentifier: Self.newTabButton, at: 1)
            bar?.insertItem(withItemIdentifier: Self.tabsItem, at: 1)
        } else if tabsOnTop, tabStrip.alphaValue < 1 {
            // The tab list was hidden again while the tabs faded out.
            tabStrip.animator().alphaValue = 1
        } else if !tabsOnTop, shown, tabStrip.alphaValue == 1 {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Chrome.animation
                tabStrip.animator().alphaValue = 0
            }) { [weak self] in self?.putBackHeader() }
        }
        // The buttons that came or went with the tabs change the room.
        fit()
    }

    /// The tabs have faded out: the header comes back in their place, unless the tab list was hidden again meanwhile.
    private func putBackHeader() {
        guard !tabsOnTop else { return }
        usage.close()
        for identifier in [Self.tabsItem, Self.newTabButton, Self.usageButton] { remove(identifier) }
        tabStrip.alphaValue = 1
        // The header fades in where the tabs faded out.
        header.alphaValue = 0
        bar?.insertItem(withItemIdentifier: Self.headerItem, at: 1)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            header.animator().alphaValue = 1
        }
        fit()
    }

    // MARK: Room

    /// The header, and the tabs along the top in its place, get the room in the terminal's column.
    @objc func fit() {
        let room = Self.room(in: columns.splitViewItems[1].viewController.view.frame.width,
                             beside: bar?.items.map(\.itemIdentifier) ?? [], panelIsOpen: panel.isOpen)
        header.room = room.header
        tabStrip.room = room.tabs
    }

    /// The terminal's column less the buttons over it, of those in the toolbar: all of them while the right panel is hidden,
    /// else those left of the panel.
    static func room(in column: CGFloat, beside items: [NSToolbarItem.Identifier], panelIsOpen: Bool)
        -> (header: CGFloat, tabs: CGFloat)
    {
        let overPanel: Set = panelIsOpen ? [panelSwitch, panelButton] : []
        let buttons = items.filter { !overPanel.contains($0) }.compactMap { buttonWidths[$0] }.reduce(0, +)
        return (max(0, column - buttons - headerMargin), max(0, column - buttons - tabsMargin))
    }
}
