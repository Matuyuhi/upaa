import AppKit

/// One window with tabs, laid out as design M5 on AppKit's own window parts. A tab is one terminal, or split views with
/// terminals (panes) at their ends. Each pane has its own shell, and a tab is named after the title its focused pane's
/// program set.
/// A split view controller holds the tab list as its sidebar, the selected tab in the middle with a footer under it
/// (the shell, the focused pane's size, what in the config could not be used and the main keys), and the changed files
/// of the focused pane's git repository (Cmd-J) or the web addresses the tab's panes printed (Shift-Cmd-J) as the right
/// panel. The toolbar holds the split buttons and the right panel's, and shows the tab's name with its directory and
/// branch. Cmd-B hides the tab list, and the tabs move into the toolbar, in place of the title (design A3, tabs along
/// the top). Where the traffic lights, the glass, the toolbar and the panels go, and how they move, is AppKit's.
/// Behind them all is the window's ground (Backdrop): the terminal's background color over a color gradient, as
/// translucent as the config says; the terminal draws no background of its own and runs up under the toolbar, its
/// text below it.
/// The menu actions reach this object through the responder chain, as the window's delegate.
final class TabbedWindow: NSObject, NSWindowDelegate {

    let window: NSWindow
    /// Makes a terminal whose shell starts in the given directory, below the given screen (VT sequences).
    let makeTerminal: (String?, [UInt8]) throws -> TerminalView
    /// The app's config, as it is now: which panels the window has (applyPanels).
    let config: () -> Config
    var tabs: [Tab] = []
    var selected = 0
    /// Tells the window from the others open, and the system keeps it with the window: the tabs from last time open in the
    /// window that has their number (LastPane.windows).
    var number = 0 {
        didSet { window.invalidateRestorableState() }
    }
    /// The repositories and branches of the folders the panes are in.
    let checkouts = GitCheckouts()
    /// The projects whose tabs are put away in the tab list; nil is the tabs outside a repository.
    var folded: Set<Project?> = []
    /// Closed tabs of every window, for Cmd-Shift-T and File > Recent Tabs.
    let closed: ClosedTabs
    /// The window closed (its last tab closed, or the window itself).
    var onClose: (() -> Void)?
    /// Something calls for the user, or the tabs were brought up to date, which a bell seen or a tab closed changes: the app
    /// counts the tabs with a bell in the Dock (bells) and those where Claude Code waits (waitingTabs), and keeps the
    /// Mac awake or lets it sleep (claudeStatuses).
    var onBells: ((DockCall?) -> Void)?
    /// How many of its tabs have a bell not seen yet, or a question about the clipboard that shows.
    var bells: Int { tabs.filter(\.rings).count }
    /// A program's notification arrived, or a long command ended, while upaa is behind other apps (#314): its tab's name,
    /// its words and its pane.
    var onNotice: ((_ tab: String, _ words: String, _ pane: TerminalView) -> Void)?
    /// The Claude Code of a tab from last time started, at its turn or before it (ResumeTurns).
    var onResume: (() -> Void)?
    /// A pane that the user asked for could not open: what could not be done, and why (StartFailure).
    var onStartFailure: ((_ title: String, _ error: Error) -> Void)?
    /// The tabs where Claude Code waits for an answer.
    var waitingTabs: [WaitingTab] {
        tabs.compactMap { tab in
            WaitingTab.order(tab.panes.compactMap { pane in
                tab.waits[ObjectIdentifier(pane)].map { WaitingTab(pane: pane.session.pid, title: name(of: tab), wait: $0) }
            }).first
        }
    }
    /// The panes to show, by their shells' process IDs, of the tabs whose Claude Code finished and that were not seen since.
    var finishedPanes: [Int32] { tabs.filter { $0.unseen == .finished }.map(\.focus.session.pid) }
    /// How many tabs Claude Code waits in, in every window, for the tab list.
    var waitingCount = 0 {
        didSet { tabList.waiting.count = waitingCount }
    }
    /// What the Claude Code in each pane is doing, also those a tab does not show: it shows the one that needs the user
    /// most.
    var claudeStatuses: [ClaudeStatus] { tabs.flatMap { tab in tab.panes.compactMap(tab.status(of:)) } }

    /// The window's mascot says words in a bubble beside it (#262, #320). Every pane is told, and the one that draws it says them.
    func say(_ words: String) {
        for tab in tabs { tab.panes.forEach { $0.say(words) } }
    }
    private var timer: Timer?

    /// The tab list, the selected tab and the right panel, side by side.
    let columns = NSSplitViewController()
    let tabList: TabList
    /// A tab's menu, in either place.
    private(set) lazy var tabMenu = TabMenu { [weak self] in self?.refresh() }
    /// The host's left and right edges, moved in from the window's edges while the tabs are along the top.
    private var hostEdges: [NSLayoutConstraint] = []
    /// Holds the selected tab's view.
    private let host = PaneHost()
    let footer = Footer()
    let toolbar: WindowToolbar
    /// The newer version, if there is one.
    var update = UpdateState(canInstall: false) {
        didSet {
            footer.installing = update.installing
            updateNotice?.update = update
            if update.noticed != oldValue.noticed, let notice = updateNotice { window.contentViewController?.dismiss(notice) }
            toolbar.update = update
        }
    }
    /// The update notice's sheet while it shows.
    var updateNotice: UpdateNotice? {
        window.contentViewController?.presentedViewControllers?.lazy.compactMap { $0 as? UpdateNotice }.first
    }
    /// The sheet of File > Open Past Claude Session or Choose from Recent Tabs while it shows, which goes with the window if
    /// the window closes first. One at a time.
    var listSheet: ListSheet?
    /// The last menu that opened on this window (menuOpened). AppKit stops drawing an open one when the window closes, but
    /// leaves it the keys, and its items act on the closed window (#757), so it is closed then.
    weak var openMenu: NSMenu?
    let sidePanel: SidePanel

    /// How far the tab list can be dragged.
    private static let tabListWidths = (min: CGFloat(180), max: CGFloat(360))
    /// Design A3 puts the text this far from the window's edges while the tabs are along the top.
    private static let topTabsTextInset: CGFloat = 18
    /// Whether the tabs were last along the top (the tab list hidden), so that the next window, and the next launch,
    /// opens the same way (#13), as Finder and Xcode keep their sidebars.
    private static let tabsOnTopKey = "tabs-on-top"
    /// How often the tabs and the panel read the panes' directories, programs, files and links, and the app keeps the
    /// Claude Code sessions read (AppDelegate.keepPanes).
    static let readInterval: TimeInterval = 3

    /// config is the config the window's ground is drawn with, read each time it is drawn.
    init(window: NSWindow, first: TerminalView, config: @escaping () -> Config, closed: ClosedTabs,
         makeTerminal: @escaping (String?, [UInt8]) throws -> TerminalView) {
        self.window = window
        self.closed = closed
        self.makeTerminal = makeTerminal
        self.config = config
        tabList = TabList(config: config)
        sidePanel = SidePanel(config: config)
        toolbar = WindowToolbar(window: window, columns: columns, panel: sidePanel, config: config)
        super.init()
        showKeys()

        // The window was made to fit the terminal; the parts around it are added here.
        let terminalSize = window.contentRect(forFrameRect: window.frame).size
        let root = NSViewController()
        // Sized to the terminal, so that the window does not shrink below its title bar when the root is set.
        root.view = Backdrop(frame: NSRect(origin: .zero, size: terminalSize), config: config)
        root.addChild(columns)
        root.view.addSubview(columns.view)
        columns.view.pin(to: root.view)

        let sidebar = NSSplitViewItem(sidebarWithViewController: tabList)
        sidebar.minimumThickness = Self.tabListWidths.min
        sidebar.maximumThickness = Self.tabListWidths.max
        columns.splitViewItems = [sidebar, NSSplitViewItem(viewController: terminalArea()), sidePanel.item]
        let tabStrip = toolbar.tabStrip
        tabStrip.onSelect = { [weak self] index in
            guard let self, index != self.selected else { return }
            self.select(index)
        }
        tabStrip.onClose = { [weak self] in self?.askToClose(tab: $0) }
        tabStrip.onMove = { [weak self] in self?.moveTab($0, by: $1) }
        tabStrip.onMenu = { [weak self] index, menu in
            guard let self else { return }
            self.tabMenu.fill(menu, for: self.tabs[index])
        }
        tabList.onClose = tabStrip.onClose
        tabList.onMove = tabStrip.onMove
        tabList.onMenu = tabStrip.onMenu
        tabList.onFold = { [weak self] project in
            guard let self else { return }
            self.folded.formSymmetricDifference([project])
            self.refresh()
        }
        tabList.onMoveProject = { [weak self] project, by in
            guard let self else { return }
            self.arrange(self.groups.order(moving: project, by: by))
            self.refresh()
        }
        footer.onOpen = { [weak self] id in
            guard let self, let pane = self.tabs[self.selected].folded.first(where: { ObjectIdentifier($0) == id }) else { return }
            self.show(pane)
        }
        checkouts.onChange = { [weak self] in self?.refresh() }
        NotificationCenter.default.addObserver(self, selector: #selector(placeTabs(_:)),
                                               name: NSSplitView.didResizeSubviewsNotification, object: columns.splitView)
        // The header follows the terminal's column through each step of a panel opening or closing, which the split
        // view's own notification does not always reach the end of.
        let column = columns.splitViewItems[1].viewController.view
        column.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(toolbar, selector: #selector(WindowToolbar.fit),
                                               name: NSView.frameDidChangeNotification, object: column)
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        tabList.onSelect = { [weak self] index in
            guard let self, index != self.selected else { return }
            self.select(index)
        }
        sidePanel.changes.onAsk = { [weak self] in self?.ask($0) }

        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentViewController = root
        toolbar.install(for: self)
        window.isReleasedWhenClosed = false
        window.delegate = self
        // The terminal runs under the toolbar, so the window is taller by the toolbar, and wider by the tab list unless
        // the tabs are along the top.
        let top = UserDefaults.standard.bool(forKey: Self.tabsOnTopKey)
        let toolbarHeight = window.frame.height - window.contentLayoutRect.height
        window.setContentSize(NSSize(
            width: terminalSize.width + (top ? 0 : Chrome.tabPanelWidth + columns.splitView.dividerThickness),
            height: terminalSize.height + toolbarHeight + Chrome.footerHeight))
        root.view.layoutSubtreeIfNeeded()
        columns.splitView.setPosition(Chrome.tabPanelWidth, ofDividerAt: 0)
        sidebar.isCollapsed = top
        toolbar.fit()

        watch(first)
        tabs.append(Tab(first))
        select(0)
        // The tabs follow the shells' directories and programs, and the panel the files and links, without a signal from any,
        // also while a menu or an alert is open, as upaa wait goes by what is read here (#761).
        let timer = Timer(timeInterval: Self.readInterval, repeats: true) { [weak self] _ in
            self?.readClaude()
            self?.endReports()
            self?.refresh()
            self?.readPanels()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func windowDidResize(_ notification: Notification) {
        window.invalidateRestorableState()
    }

    /// In full screen the toolbar moves into a window of its own, and AppKit puts an opaque gray box behind its part
    /// over a full-height tab list (measured on macOS 27). Not full height, the tab list still runs up under the toolbar
    /// there; in a window it would run up under the traffic lights instead of below them.
    func windowWillEnterFullScreen(_ notification: Notification) {
        columns.splitViewItems[0].allowsFullHeightLayout = false
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        columns.splitViewItems[0].allowsFullHeightLayout = true
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        columns.splitViewItems[0].allowsFullHeightLayout = true
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        columns.splitViewItems[0].allowsFullHeightLayout = false
    }

    /// A notification that came to the selected tab while another of upaa's windows was the key one is seen (#314), and so
    /// is its Claude Code that finished (#514). Its Claude Code from last time does not wait for its turn, whose command
    /// would go into what is typed.
    func windowDidBecomeKey(_ notification: Notification) {
        if selected < tabs.count, tabs[selected].unseen != nil {
            tabs[selected].unseen = nil
            refresh()
        }
        seeBell()
        resumeShown()
    }

    private static let numberKey = "number"

    /// The frame kept for the system's saved window (willEncodeRestorableState) is kept again after a move or a resize.
    func windowDidMove(_ notification: Notification) {
        window.invalidateRestorableState()
    }

    /// The system's saved window comes back at the frame it had when it was made, so the frame is kept here as well
    /// and put back once the system has restored the window. A full-screen window is left to the system.
    func window(_ window: NSWindow, willEncodeRestorableState state: NSCoder) {
        state.encode(number, forKey: Self.numberKey)
        guard !window.styleMask.contains(.fullScreen) else { return }
        state.encode(window.frameDescriptor, forKey: "frame")
    }

    func window(_ window: NSWindow, didDecodeRestorableState state: NSCoder) {
        if state.containsValue(forKey: Self.numberKey) { number = state.decodeInteger(forKey: Self.numberKey) }
        guard let frame = state.decodeObject(of: NSString.self, forKey: "frame") else { return }
        window.setFrame(from: frame as String)
        WindowFrame.keepOnScreen(window)
    }

    /// The window's close button asks first while a program runs in one of its panes. Its tabs are kept for
    /// Cmd-Shift-T, to open again one by one (#167). Quitting closes the windows without calling this
    /// (AppDelegate.applicationWillTerminate).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard running.isEmpty else {
            ask(String(localized: "Close this window?"), about: tabs.flatMap(\.panes)) { [weak self] in
                self?.keepTabs()
                self?.window.close()
            }
            return false
        }
        keepTabs()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        WindowFrame.save(of: window)
        timer?.invalidate()
        openMenu?.cancelTracking()
        onClose?()
    }

    /// The middle of the window: the selected tab, and the footer under it, its text in line with the terminal's.
    private func terminalArea() -> NSViewController {
        host.wantsLayer = true
        host.layer?.masksToBounds = true
        let view = NSView(frame: NSRect(origin: .zero, size: Chrome.startSize))
        for subview in [host, footer] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        hostEdges = [host.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                     view.trailingAnchor.constraint(equalTo: host.trailingAnchor)]
        NSLayoutConstraint.activate(hostEdges + [
            host.topAnchor.constraint(equalTo: view.topAnchor),
            host.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: Renderer.paddingPoints.horizontal),
            footer.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -Renderer.paddingPoints.horizontal),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: Chrome.footerHeight),
        ])
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    /// A panel opened, closed or changed its width: the toolbar follows, and whether the tab list is hidden is kept.
    @objc private func placeTabs(_ notification: Notification) {
        toolbar.showPanelSwitch()
        // Nothing was read for the panel while it was collapsed, so one that opens reads what it shows.
        if sidePanel.hasOpened() { readPanels() }
        guard window.toolbar != nil else { return }
        let top = columns.splitViewItems[0].isCollapsed
        if top != UserDefaults.standard.bool(forKey: Self.tabsOnTopKey) { UserDefaults.standard.set(top, forKey: Self.tabsOnTopKey) }
        toolbar.placeTabs()
        // The terminal keeps its own padding inside the host.
        let edge: CGFloat = top ? Self.topTabsTextInset - Renderer.paddingPoints.horizontal : 0
        if hostEdges[0].constant != edge { hostEdges.forEach { $0.animator().constant = edge } }
    }

    // MARK: Place

    /// Shows the window behind the other, where one was or else slightly below and to the right of the other, without giving
    /// it the keyboard.
    func show(behind other: TabbedWindow, at place: NSRect?) {
        if let place { move(to: place) } else { window.cascade(from: other.window) }
        window.order(.below, relativeTo: other.window.windowNumber)
    }

    /// Where the window is, and its size; nil in full screen, which fills its screen.
    var frame: NSRect? { window.styleMask.contains(.fullScreen) ? nil : window.frame }

    /// Moves the window to where one was, with its size, unless it is in full screen. Animated if it shows, and there once
    /// this returns.
    func move(to place: NSRect) {
        guard frame != nil else { return }
        window.setFrame(WindowFrame.onScreen(place), display: true, animate: window.isVisible)
    }

    /// Gives the window the keyboard, in front of the others.
    func bringForward() {
        window.makeKeyAndOrderFront(nil)
        // It may have had the keyboard before.
        resumeShown()
    }

    /// Typed after a command for the shell, as the Return key sends it. The shell reads it once it has started.
    static let enter = "\r"

    /// Takes out the views the config turns off (changes-panel, links-panel, usage-panel), with their buttons, and
    /// puts back those it turns on; their menu items are off with them (validateMenuItem). The tab list's New Claude Tab
    /// button follows claude.
    /// Called with each refresh, so a change to the file comes in without one of its own.
    private func applyPanels() {
        let config = config()
        tabList.hasClaude = config.claude
        sidePanel.follow(config)
        tabList.hasUsage = config.usagePanel
        toolbar.follow(config)
    }

    // MARK: Tabs and panes

    func tab(of terminal: TerminalView) -> Tab? {
        tabs.first { $0.panes.contains(terminal) }
    }

    /// Whether the user looks at the tab: it is the one shown in upaa's key window.
    func isLookedAt(_ tab: Tab) -> Bool {
        NSApp.isActive && window.isKeyWindow && selected < tabs.count && tab === tabs[selected]
    }

    /// What open returns, or nil once the user is told why no pane opened (#586).
    @discardableResult
    func attempt(_ title: String, _ open: () throws -> TerminalView) -> TerminalView? {
        do {
            return try open()
        } catch {
            onStartFailure?(title, error)
            return nil
        }
    }

    /// Opens a tab to the right of the pane's, in the given directory or else the pane's, and returns its pane. Throws a
    /// StartFailure.
    func openTab(after pane: TerminalView, in directory: String? = nil) throws -> TerminalView {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(pane) }) else { throw StartFailure.other }
        let terminal = try makeTerminal(directory ?? tabs[index].directory(of: pane), [])
        watch(terminal)
        let tab = Tab(terminal)
        // Until its folder is read (project(of:)): most often it is this one's.
        tab.project = tabs[index].project
        tabs.insert(tab, at: index + 1)
        select(index + 1)
        return terminal
    }

    /// Opens a tab as newTab does, but in the folder, and brings the window to the front (a folder opened with upaa).
    func openTab(in folder: String) -> TerminalView? {
        window.makeKeyAndOrderFront(nil)
        return attempt(StartFailure.newTab) { try openTab(after: tabs[selected].focus, in: folder) }
    }

    func select(_ tab: Tab) {
        if let index = tabs.firstIndex(where: { $0 === tab }) { select(index) }
    }

    func select(_ index: Int) {
        let tab = tabs[index]
        if tab.top.superview == nil {
            folded.remove(tab.project)
            show(tab)
        }
        selected = index
        // A tab from last time that is picked starts its focused pane's Claude Code now, not waiting for its turn.
        resume(tab.focus)
        tab.unseen = nil
        if NSApp.isActive { see(tab) }
        window.makeFirstResponder(tab.focus)
        refresh()
        readPanels()
    }

    /// upaa became the active app or its window the key one, or a key was pressed in the selected tab: its bell is seen.
    func seeBell() {
        guard selected < tabs.count, tabs[selected].bell || tabs[selected].ended != nil else { return }
        see(tabs[selected])
        refresh()
    }

    /// The tab's bell is seen, with the notification that came with it, and how its last long command ended.
    private func see(_ tab: Tab) {
        tab.bell = false
        tab.notice = nil
        tab.ended = nil
    }

    /// Puts the tab in the host, in place of the one shown. A pane that was in a split view keeps what the split view
    /// set on it, so the host sizes its view directly rather than through autoresizing or constraints.
    func show(_ tab: Tab) {
        // A zoomed pane goes over the others, which stay laid out under it, hidden.
        tab.top.isHidden = tab.zoom != nil
        let views = [tab.top, tab.zoom?.pane].compactMap { $0 }
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = []
            // One that is there stays as it is, with the keyboard (replace).
            if view.superview !== host { host.addSubview(view) }
        }
        // After those, as one can be in the view it takes the place of (replace).
        for view in host.subviews where !views.contains(view) { view.removeFromSuperview() }
        // A new tab is laid out and fitted now rather than at the window's next layout, so it never shows without its
        // grid, and its shell, started at the config's size, is resized at once (#166).
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        for pane in tab.open where pane.gridSize == (0, 0) { pane.fitGrid() }
    }

    /// Lays the tab out now and does then. A tab that does not show is put under the one that does for that long, hidden, since
    /// its panes get their sizes, and their screen's scale, in the window only.
    func layOut(_ tab: Tab, _ then: () -> Void) {
        let isShown = tab.top.superview != nil
        if !isShown {
            tab.top.isHidden = true
            host.addSubview(tab.top, positioned: .below, relativeTo: nil)
        }
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        then()
        if !isShown { tab.top.removeFromSuperview() }
    }

    /// Reads the repository and branch of every pane's folder, for the tabs and the header; the git state of the focused
    /// pane's, for the panel while it shows; and what every pane printed, for the links. A pane in a tab not shown is read
    /// too, so each link has the time it came.
    func readPanels() {
        if config().linksPanel {
            for pane in tabs.flatMap(\.panes) { pane.session.readLinks { [weak self] in self?.showLinks() } }
            showLinks()
        }
        // Also behind other windows, so that the tabs do not change places once this one comes to the front.
        checkouts.read(Set(tabs.flatMap(\.folders)))
        guard window.occlusionState.contains(.visible) else { return }
        sidePanel.read(tabs[selected].directory(of: tabs[selected].focus))
        tabList.readUsage()
        toolbar.usage.refresh()
    }

    /// Puts a line of the changes into the input of the tab's Claude Code, and the keyboard with it, for the user to go on
    /// and send (#491). What Claude Code is doing and its folder are read again first, as the last read may be a few seconds
    /// old: the line does not go into an answer, nor into the shell of one that has quit.
    private func ask(_ mention: LineMention) {
        readClaude()
        let tab = tabs[selected]
        guard let pane = tab.asked, tab.status(of: pane) != .asking, let folder = tab.directory(of: pane) else {
            NSSound.beep()
            return refresh()
        }
        focus(pane)
        // It has no line break or control character, which a paste asks about (TerminalView.pasteText).
        _ = pane.session.paste(mention.text(in: folder), allowUnsafe: false)
    }

    /// The selected tab's links.
    private func showLinks() {
        guard selected < tabs.count else { return }
        sidePanel.list(tabs[selected].panes.flatMap(\.session.links))
    }

    // MARK: Layout

    /// Brings the tab list, the panes and the window's title up to date. A new title from a program leaves the window's and
    /// the tabs' projects (naming) to the next one, readInterval later at most: setting the window's took over a third of
    /// the CPU a title cost, and Claude Code changes its title several times a second as it works (#377). What a title does
    /// not change, the panes and the panels, is left to it too.
    func refresh(naming: Bool = true) {
        followWaits(now: Date())
        if naming { group() }
        let groups = self.groups.groups
        let tab = tabs[selected]
        let titles = tabs.map(name(of:))
        // The title still names the window in the Window menu and Mission Control; the header shows it.
        if naming { window.title = titles[selected] }
        toolbar.header.show(name: titles[selected], place: place(of: tab), branch: tab.checkout?.branch, waiting: waiting(in: tab))
        tabList.show(zip(titles, tabs).map {
            let detail = detail(of: $1, grouped: !groups.isEmpty)
            return TabList.Item(id: $1.id, title: $0, lead: detail.lead, detail: detail.rest, dot: dot(of: $1),
                                waiting: $1.claude == .asking, bell: $1.rings, colors: $1.colors, notice: $1.notice,
                                ended: $1.ended?.command, progress: $1.progress, opening: $1.opening != nil)
        }, groups: groups, selected: selected)
        toolbar.tabStrip.show(zip(tabs, titles).map {
            (id: $0.id, title: $1, dot: dot(of: $0), waiting: $0.claude == .asking, bell: $0.rings,
             colors: $0.colors, progress: $0.progress, opening: $0.opening != nil, project: groups.isEmpty ? nil : $0.project)
        }, selected: selected)
        guard naming else { return }
        sidePanel.changes.claude = tab.asked.flatMap(tab.status(of:))

        // A split or a closed pane can change which panes are along the top.
        host.needsLayout = true
        let panes = tab.open
        for pane in panes {
            // One that asks is not faded, or its question would look as if it could not be answered.
            let stands = panes.count == 1 || pane === tab.focus || pane.questions.current != nil
            pane.alphaValue = stands ? 1 : Chrome.inactivePaneAlpha
            pane.output.hasButton = config().claudeOutputButton
            pane.output.claude = claudeState(beside: pane)
        }
        footer.folded = folded(in: tab)
        // One mascot in the window, whatever its tabs and splits (#144): in each tab's last open pane, or its zoomed one, at
        // the window's bottom-right corner, where a single pane has it. The hidden tabs keep theirs, so a switch does
        // not greet.
        for other in tabs {
            let corner = other.zoom?.pane ?? other.open.last
            for pane in other.panes { pane.setMascot(pane.session.config?.mascot == true && pane === corner) }
        }
        applyPanels()
        showSize()
        onBells?(nil)
    }

    /// Keeps since when each pane's Claude Code has waited for the user. A refresh follows every change of what one does.
    private func followWaits(now: Date) {
        for tab in tabs {
            tab.waits = Dictionary(uniqueKeysWithValues: tab.panes.compactMap { pane in
                let id = ObjectIdentifier(pane)
                return ClaudeWait(tab.state(of: pane), said: tab.report(of: pane), after: tab.waits[id], now: now).map { (id, $0) }
            })
        }
    }

    /// The footer and the buttons' tips name the keys that the config binds.
    func showKeys() {
        let config = config()
        footer.showKeys(config)
        toolbar.showKeys()
        toolbar.tabStrip.closeTip = config.tip(String(localized: "Close Tab"), for: "close_tab")
        tabList.showKeys(config)
    }

    func showSize() {
        guard selected < tabs.count else { return }
        let size = tabs[selected].focus.gridSize
        footer.show(cols: size.cols, rows: size.rows)
    }

    /// The title the focused pane's program set, or else the name of the program, as in the tab list's second line; the
    /// folder's name while the tab waits to open a session from last time.
    func name(of tab: Tab) -> String {
        tab.opening.map { ($0 as NSString).lastPathComponent } ?? tab.focus.session.name
    }

    /// The tab list's second line: the focused pane's directory and the program running in it, or its shell while that waits
    /// for input. With the tabs grouped by project (#489), the branch is in the directory's place, unless the pane is in
    /// another repository or on no branch.
    private func detail(of tab: Tab, grouped: Bool) -> TabDetail {
        if let folder = tab.opening { return TabDetail(openingIn: folder) }
        // Under its project's heading the branch says more than the folder.
        let branch = grouped && tab.checkout?.project == tab.project ? tab.checkout?.branch : nil
        return TabDetail(place: branch ?? place(of: tab), program: tab.focus.session.running ?? Footer.shell,
                         claude: tab.claude, need: tab.asking?.need)
    }

    /// The focused pane's directory, with ~ for home.
    private func place(of tab: Tab) -> String {
        Chrome.place(tab.directory(of: tab.focus) ?? "")
    }
}
