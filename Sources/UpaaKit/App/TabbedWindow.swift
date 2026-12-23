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
final class TabbedWindow: NSObject, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation, NSPopoverDelegate {
    final class Tab {
        /// The terminal, or the split view that holds the tab's panes.
        var top: NSView
        /// The pane that has (or last had) the keyboard.
        var focus: TerminalView
        /// A pane wrote to its screen while another tab was shown, or its Claude Code's turn ended or it started to ask
        /// while the tab was not being looked at (isLookedAt), and the tab has not been seen since.
        var unseen: Unseen?
        /// A pane rang the bell while the tab was not being looked at (another tab was shown, or upaa was not the
        /// active app), and the tab has not been seen since (#270).
        var bell = false
        /// The newest notification a program in the tab sent while the tab was not being looked at, until it is seen
        /// with its bell (#314).
        var notice: String?
        /// How the last long command that ended while the tab was not being looked at did, and its pane, until the tab is
        /// seen with its bell or that pane runs another.
        var ended: (pane: ObjectIdentifier, command: CommandEnd)?
        /// The question about a program's clipboard read, asked from one of its panes, shows on the window (#356).
        var asksClipboard = false
        /// Whether the tab has the bell's mark and counts in the Dock.
        var rings: Bool { bell || asksClipboard }
        /// How far along a program in the tab says it is: the focused pane's, or else the first pane's that says (#314).
        var progress: TerminalSession.Progress? {
            focus.session.progress ?? panes.lazy.compactMap(\.session.progress).first
        }
        /// What the Claude Code in each of its panes is doing and where it works; read with the directories and programs.
        var claudes: [ObjectIdentifier: ClaudeCode] = [:]
        /// What the Claude Code in each of its panes says it is doing (OSC 7501, #350), as soon as it says, also on the
        /// far side of ssh, where there is no status file to read.
        var said: [ObjectIdentifier: ClaudeReport] = [:]
        /// The Claude Codes in its panes that wait for the user, as of the last refresh.
        var waits: [ObjectIdentifier: ClaudeWait] = [:]
        /// What a pane's Claude Code is doing: what it says, or else what its status file says; nil without one.
        func status(of pane: TerminalView) -> ClaudeStatus? {
            let id = ObjectIdentifier(pane)
            return said[id]?.current ?? claudes[id]?.status
        }
        /// What the tab's Claude Code that asks said about it: the focused pane's, or else the first pane's; nil when
        /// none said, as one known only from its status file.
        var asking: ClaudeReport? {
            ([focus] + panes).lazy.compactMap(self.report(of:)).first { $0.status == .asking }
        }
        /// What a pane's Claude Code said, or, while an ssh that it runs asks (#540), the question.
        func report(of pane: TerminalView) -> ClaudeReport? {
            pane.questions.current.map { ClaudeReport(question: $0.title) } ?? said[ObjectIdentifier(pane)]
        }
        /// What a pane's Claude Code is doing, where an ssh that it runs and that asks counts as it asking.
        func state(of pane: TerminalView) -> ClaudeStatus? { pane.questions.current == nil ? status(of: pane) : .asking }
        /// The Claude Code that needs the user most, nil without one.
        var claude: ClaudeStatus? { panes.compactMap(state(of:)).max() }
        /// The Claude Code in a pane, not one on the far side of ssh. It is read every few seconds, so one that has since
        /// quit no longer counts.
        func running(in pane: TerminalView) -> ClaudeCode? {
            claudes[ObjectIdentifier(pane)].flatMap { $0.pid == pane.session.foreground ? $0 : nil }
        }
        /// A pane's directory: where its Claude Code works (a worktree, or a folder it moved to), else the shell's. The
        /// changes, the branch, the place shown, and new tabs and panes follow it.
        func directory(of pane: TerminalView) -> String? {
            running(in: pane)?.directory ?? pane.session.cwd
        }
        /// The pane whose Claude Code gets the lines of the changes (#491): the focused one, or else the first with one.
        var asked: TerminalView? { ([focus] + panes).first { running(in: $0) != nil } }
        /// Where its panes are, the first's before the others': the folder of its shell, which stays when the Claude Code
        /// in it goes to another one, then that Claude Code's.
        var folders: [String] { panes.flatMap { [$0.session.cwd, directory(of: $0)] }.compactMap { $0 } }
        /// Whether the upaa command may read, type into and close its panes, and run a command in a new pane when called
        /// from one of them; set in the tab's menu.
        var access = RemoteAccess.ask
        /// The name's color and the background's, set in the tab's menu or with the upaa command (#302).
        var colors = TabColors()
        /// While the focused pane fills the tab (Shift-Cmd-Return), what holds its place among the other panes.
        fileprivate var zoom: ZoomSlot?
        /// The Claude Code session from last time that each of its panes opens again, and its folder, until its turn
        /// comes (#382), the panes' shells started.
        var resuming: [ObjectIdentifier: (session: String, cwd: String)] = [:]
        /// The repository it is grouped under, nil outside one, and the one the focused pane is in with its branch, both
        /// as last read (TabbedWindow.group).
        var project: Project?
        var checkout: GitCheckout?
        /// The focused pane's folder while that pane waits for its turn: the tab shows faded. Its turn comes before the
        /// others' in the tab.
        var opening: String? { resuming[ObjectIdentifier(focus)]?.cwd }
        /// Names the tab in the panes kept for the next launch (LastPane.tab) and among the closed tabs.
        let id = UUID()

        init(_ terminal: TerminalView) {
            top = terminal
            focus = terminal
        }

        /// Panes from left to right, top to bottom.
        var panes: [TerminalView] { terminals(in: top) }
    }

    let window: NSWindow
    /// Makes a terminal whose shell starts in the given directory, below the given screen (VT sequences).
    private let makeTerminal: (String?, [UInt8]) throws -> TerminalView
    /// The app's config, as it is now: which panels the window has (applyPanels).
    private let config: () -> Config
    private(set) var tabs: [Tab] = []
    private var selected = 0
    /// Tells the window from the others open, and the system keeps it with the window: the tabs from last time open in the
    /// window that has their number (LastPane.windows).
    var number = 0 {
        didSet { window.invalidateRestorableState() }
    }
    /// The repositories and branches of the folders the panes are in.
    private let checkouts = GitCheckouts()
    /// The projects whose tabs are put away in the tab list; nil is the tabs outside a repository.
    private var folded: Set<Project?> = []
    /// The tabs by project, in no groups with tabs-by-project = false.
    private var groups: TabGroups {
        let byProject = config().tabsByProject
        return TabGroups(tabs.map { byProject ? $0.project : nil }, folded: folded)
    }
    /// Closed tabs of every window, for Cmd-Shift-T and File > Recent Tabs.
    private let closed: ClosedTabs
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
    private let columns = NSSplitViewController()
    private let tabList: TabList
    /// The tabs in the toolbar while the tab list is hidden.
    private let tabStrip = TabStrip()
    /// The selected tab's name, place and branch in the toolbar, while the tabs are in the tab list.
    private let header = Header()
    /// The host's left and right edges, moved in from the window's edges while the tabs are along the top.
    private var hostEdges: [NSLayoutConstraint] = []
    /// Holds the selected tab's view.
    private let host = Host()
    private let sizeLabel = Chrome.label("", size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
    /// The main keys, as the config binds them (showKeys).
    private let keysLabel = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    /// The first of the problems, and how many more. A click opens Settings, which lists them all.
    private let problemButton = NSButton(title: "", image: NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                                                                   accessibilityDescription: nil)!,
                                         target: nil, action: #selector(AppDelegate.showSettings(_:)))
    /// What in the config could not be used. The footer shows it until a reload of the config finds none.
    var problems: [String] = [] {
        didSet {
            problemButton.isHidden = problems.isEmpty
            guard let first = problems.first else { return }
            problemButton.title = problems.count == 1 ? first : String(localized: "\(first) (\(problems.count - 1) more)")
            problemButton.toolTip = problems.joined(separator: "\n")
        }
    }
    /// In the footer beside the main keys.
    private let updatingNote = UpdatingNote()
    /// Puts the main keys in the footer as the config binds them (⌘D Split); a command with no key is left out.
    func showKeys(_ config: Config) {
        let commands = [("new_split:right", String(localized: "Split")), ("start_search", String(localized: "Find")),
                        ("toggle_tab_bar", String(localized: "Tabs"))]
        keysLabel.stringValue = commands.compactMap { command, name in config.keys(for: command).map { "\($0) \(name)" } }
            .joined(separator: " · ")
    }
    /// The newer version, if there is one. The toolbar has a button that opens its notice, until Later, in a capsule of
    /// its own after the title, apart from the buttons that act on the panes.
    var update = UpdateState(canInstall: false) {
        didSet {
            updatingNote.installing = update.installing
            updateNotice?.update = update
            rename(Self.updateButton, updateName)
            guard update.noticed != oldValue.noticed else { return }
            if let notice = updateNotice { window.contentViewController?.dismiss(notice) }
            show(Self.updateButton, update.noticed != nil)
        }
    }
    private var updateName: String {
        update.installing ? String(localized: "Updating…")
            : update.needsOnlyRestart ? String(localized: "Restart to Update") : String(localized: "Update Available")
    }
    /// How many tabs the last quit left to open again (#147, #422). The toolbar has a button that opens them while there
    /// are any, beside the update's.
    var lastTabs = 0 {
        didSet {
            guard lastTabs != oldValue else { return }
            show(Self.lastTabsButton, lastTabs > 0)
            rename(Self.lastTabsButton, lastTabsName)
        }
    }
    private var lastTabsName: String { String(localized: "Reopen Tabs from Last Time (\(lastTabs))") }

    private func rename(_ button: NSToolbarItem.Identifier, _ name: String) {
        let item = window.toolbar?.items.first { $0.itemIdentifier == button }
        item?.label = name
        item?.toolTip = name
        item?.image?.accessibilityDescription = name
    }

    /// Puts a button of its own after the header into the toolbar, or takes it out.
    private func show(_ button: NSToolbarItem.Identifier, _ shown: Bool) {
        guard let space = window.toolbar?.items.firstIndex(where: { $0.itemIdentifier == .flexibleSpace }) else { return }
        put(button, shown, at: space)
        fitToolbar()
    }

    /// Puts the item into the toolbar at the index if it is not there, or takes it out, and returns where the item to
    /// follow it goes.
    @discardableResult
    private func put(_ identifier: NSToolbarItem.Identifier, _ shown: Bool, at index: Int) -> Int {
        guard let toolbar = window.toolbar else { return index }
        if let at = toolbar.items.firstIndex(where: { $0.itemIdentifier == identifier }) {
            if shown { return at + 1 }
            toolbar.removeItem(at: at)
            return at < index ? index - 1 : index
        }
        guard shown else { return index }
        toolbar.insertItem(withItemIdentifier: identifier, at: index)
        return index + 1
    }
    /// The usage, under its toolbar button.
    private var popover: NSPopover?
    /// The update notice's sheet while it shows.
    private var updateNotice: UpdateNotice? {
        window.contentViewController?.presentedViewControllers?.lazy.compactMap { $0 as? UpdateNotice }.first
    }
    /// The sheet of File > Open Past Claude Session or Choose from Recent Tabs while it shows, which goes with the window if
    /// the window closes first. One at a time.
    private var listSheet: ListSheet?
    /// The click whose press closed the popover: it closes on any press outside it, its button's too, and that click's
    /// release on the button, which runs the button's action, leaves it closed instead of opening it again.
    private var closingClick: Int?
    /// The usage's popover, while the tabs are along the top: its width, and the most height it takes before its rows
    /// scroll. Its height otherwise follows the rows'.
    private static let usagePopover = (width: CGFloat(260), maxHeight: CGFloat(420))
    private let changes = ChangesPanel()
    private let links = LinksPanel()
    private var panel: NSSplitViewItem!
    /// Whether the right panel was collapsed at the last resize, to tell when dragging its divider opens it.
    private var panelWasCollapsed = true

    /// How far the tab list can be dragged, and the right panel widened.
    private static let tabListWidths = (min: CGFloat(180), max: CGFloat(360))
    private static let sidePanelMaxWidth: CGFloat = 480
    /// The toolbar's buttons' widths, which the toolbar does not give (#290): as their accessibility frames have them on
    /// macOS 27, the update, new tab and usage buttons' as the last sessions'. The toolbar moves its buttons into its
    /// overflow menu rather than narrow the header or the tabs along the top, so those are given the room the buttons
    /// leave (fitToolbar).
    private static let buttonWidths: [NSToolbarItem.Identifier: CGFloat] = [
        splitRight: 40, splitDown: 39, findButton: 42, panelSwitch: 53, panelButton: 44, updateButton: 40, lastTabsButton: 40,
        newTabButton: 40, usageButton: 40,
    ]
    /// What of the terminal's column the header leaves to the toolbar besides the buttons (#183): its margins, and
    /// more than the 8 points it wants between the header and the buttons; the window's own title left 15 in the CI
    /// shots, and this leaves 22.
    private static let headerMargin: CGFloat = 34
    /// What of the terminal's column the tabs along the top leave besides the buttons (#293): the traffic lights before
    /// them and the toolbar's margins, which came to 100 in the CI shots (a strip any wider sent buttons into the
    /// overflow menu), and 8 more, so that the tabs' capsule stays 15 from the buttons, as the window's own title did.
    private static let tabsMargin: CGFloat = 108
    /// Design A3 puts the text this far from the window's edges while the tabs are along the top.
    private static let topTabsTextInset: CGFloat = 18
    /// Whether the tabs were last along the top (the tab list hidden), so that the next window, and the next launch,
    /// opens the same way (#13), as Finder and Xcode keep their sidebars.
    private static let tabsOnTopKey = "tabs-on-top"
    /// How often the tabs and the panel read the panes' directories, programs, files and links, and the app keeps the
    /// Claude Code sessions read (AppDelegate.keepPanes).
    static let readInterval: TimeInterval = 3
    /// The footer (A3, 2): the space between its parts and the problem button's symbol.
    private static let footerSpacing: CGFloat = 14
    private static let problemSymbolSize: CGFloat = 10

    /// config is the config the window's ground is drawn with, read each time it is drawn.
    init(window: NSWindow, first: TerminalView, config: @escaping () -> Config, closed: ClosedTabs,
         makeTerminal: @escaping (String?, [UInt8]) throws -> TerminalView) {
        self.window = window
        self.closed = closed
        self.makeTerminal = makeTerminal
        self.config = config
        tabList = TabList(config: config)
        super.init()
        changes.editor = { config().editor }
        links.config = config
        showKeys(config())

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
        // The panel holds both views, one of them hidden.
        let sides = NSView()
        for view in [changes, links] {
            sides.addSubview(view)
            view.pin(to: sides)
        }
        links.isHidden = true
        if #available(macOS 14.0, *) {
            panel = NSSplitViewItem(inspectorWithViewController: Self.controller(sides, inset: Chrome.sideInset))
        } else {
            panel = NSSplitViewItem(viewController: Self.controller(sides, inset: Chrome.sideInset))
            panel.canCollapse = true
        }
        panel.minimumThickness = Chrome.sidePanelWidth
        panel.maximumThickness = Self.sidePanelMaxWidth
        panel.isCollapsed = true
        columns.splitViewItems = [sidebar, NSSplitViewItem(viewController: terminalArea()), panel]
        tabStrip.onSelect = { [weak self] index in
            guard let self, index != self.selected else { return }
            self.select(index)
        }
        tabStrip.onClose = { [weak self] in self?.askToClose(tab: $0) }
        tabStrip.onMove = { [weak self] in self?.moveTab($0, by: $1) }
        tabStrip.onMenu = { [weak self] index, menu in self?.fillMenu(menu, tab: index) }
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
        checkouts.onChange = { [weak self] in self?.refresh() }
        NotificationCenter.default.addObserver(self, selector: #selector(placeTabs(_:)),
                                               name: NSSplitView.didResizeSubviewsNotification, object: columns.splitView)
        // The header follows the terminal's column through each step of a panel opening or closing, which the split
        // view's own notification does not always reach the end of.
        let column = columns.splitViewItems[1].viewController.view
        column.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(fitToolbar),
                                               name: NSView.frameDidChangeNotification, object: column)
        tabList.onSelect = { [weak self] index in
            guard let self, index != self.selected else { return }
            self.select(index)
        }
        changes.onAsk = { [weak self] in self?.ask($0) }

        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentViewController = root
        let toolbar = NSToolbar(identifier: "upaa")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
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
        fitToolbar()

        watch(first)
        tabs.append(Tab(first))
        select(0)
        // The tabs follow the shells' directories and programs, and the panel the files and links, without a signal from any.
        timer = Timer.scheduledTimer(withTimeInterval: Self.readInterval, repeats: true) { [weak self] _ in
            self?.readClaude()
            self?.endReports()
            self?.refresh()
            self?.readPanels()
        }
    }

    func windowDidResize(_ notification: Notification) {
        window.invalidateRestorableState()
    }

    /// The header, and the tabs along the top in its place, get the terminal's column less the toolbar's buttons over
    /// it, those in the toolbar now: all of them while the right panel is hidden, else those left of the panel.
    @objc private func fitToolbar() {
        let column = columns.splitViewItems[1].viewController.view.frame.width
        let overPanel: Set = panel.isCollapsed ? [] : [Self.panelSwitch, Self.panelButton]
        let buttons = window.toolbar?.items.map(\.itemIdentifier).filter { !overPanel.contains($0) }
            .compactMap { Self.buttonWidths[$0] }.reduce(0, +) ?? 0
        header.room = max(0, column - buttons - Self.headerMargin)
        tabStrip.room = max(0, column - buttons - Self.tabsMargin)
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
        Self.keepOnScreen(window)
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

    /// Keeps every tab for Cmd-Shift-T, the last tab newest. The window is gone, so their places in it mean nothing in
    /// another: each is kept at the first place, so that opened one by one, the newest first, they come back side by
    /// side at the start of the window, in the order they had (#224).
    func keepTabs() {
        guard !isBlank else { return }
        for tab in tabs { keep(tab, at: 0) }
    }

    /// Whether it has only the empty tab it opened with, in which nothing was done yet.
    var isBlank: Bool { tabs.count == 1 && tabs[0].panes.allSatisfy(\.session.isBlank) }

    /// The programs running in the panes, other than their shells, in the foreground or not.
    var running: [String] { tabs.flatMap(\.panes).flatMap(\.session.programs) }

    /// Does then at once when no pane among panes runs a program other than its shell; otherwise asks first, in a
    /// sheet, as Terminal does, since closing ends those programs.
    private func ask(_ question: String, about panes: [TerminalView], then: @escaping () -> Void) {
        let running = panes.flatMap(\.session.programs)
        guard !running.isEmpty else { return then() }
        Self.alert(question, button: String(localized: "Close"), running: running).beginSheetModal(for: window) {
            if $0 == .alertFirstButtonReturn { then() }
        }
    }

    /// Asks whether to end the programs named, with the button that does it and Cancel.
    static func alert(_ question: String, button: String, running: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = ending(running)
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert
    }

    /// Which of the programs closing ends, in a sentence. The upaa command's sheet for closing a pane says it too.
    static func ending(_ running: [String]) -> String {
        let names = running.filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return names.isEmpty
            ? String(localized: "A program is running. Closing will end it.")
            : String(localized: "\(ListFormatter.localizedString(byJoining: names)) is running. Closing will end it.")
    }

    func windowWillClose(_ notification: Notification) {
        Self.saveFrame(of: window)
        timer?.invalidate()
        onClose?()
    }

    /// The name of the frame that a launch opens its window at when the system brings back none.
    static let frameName = "upaa"

    /// Keeps where the window is and its size for the next launch, unless it is full screen, which fills its screen.
    /// The window closed or quit last wins.
    static func saveFrame(of window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        window.saveFrame(usingName: frameName)
    }

    /// A window that a frame saved with other screens would leave partly off the screen comes back onto the screen it
    /// is mostly on, or the main one, made smaller if it does not fit.
    static func keepOnScreen(_ window: NSWindow) {
        let frame = onScreen(window.frame)
        if frame != window.frame { window.setFrame(frame, display: false) }
    }

    /// The frame that keepOnScreen gives a window with this one.
    private static func onScreen(_ frame: NSRect) -> NSRect {
        func shared(_ screen: NSScreen) -> CGFloat {
            let part = screen.frame.intersection(frame)
            return part.width * part.height
        }
        let screen = NSScreen.screens.filter { shared($0) > 0 }.max { shared($0) < shared($1) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return frame }
        var frame = frame
        frame.size = NSSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
        frame.origin = NSPoint(x: min(max(frame.minX, visible.minX), visible.maxX - frame.width),
                               y: min(max(frame.minY, visible.minY), visible.maxY - frame.height))
        return frame
    }

    /// The middle of the window: the selected tab, and the footer under it with the shell, the focused pane's size and
    /// the main keys, its text in line with the terminal's.
    private func terminalArea() -> NSViewController {
        let space = Chrome.spacer()
        // The keys are a reminder, so where the footer is narrow they give way first, then the problem, then Updating….
        keysLabel.lineBreakMode = .byTruncatingTail
        keysLabel.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: [
            Chrome.label(Self.shell, size: Chrome.smallText, color: .secondaryLabelColor), sizeLabel,
            Chrome.label("UTF-8", size: Chrome.smallText, color: .secondaryLabelColor), space, problemButton, updatingNote,
            keysLabel,
        ])
        footer.spacing = Self.footerSpacing
        problemButton.isBordered = false
        problemButton.imagePosition = .imageLeading
        problemButton.font = .systemFont(ofSize: Chrome.smallText)
        problemButton.symbolConfiguration = .init(pointSize: Self.problemSymbolSize, weight: .regular)
        problemButton.contentTintColor = Chrome.warning
        problemButton.lineBreakMode = .byTruncatingTail
        problemButton.setContentCompressionResistancePriority(.init(2), for: .horizontal)
        problemButton.isHidden = problems.isEmpty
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

    /// A controller whose view holds content inside its safe area (below the toolbar), inset on the other sides.
    private static func controller(_ content: NSView, inset: CGFloat) -> NSViewController {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: Chrome.sidePanelWidth, height: Chrome.startSize.height))
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    // MARK: Toolbar

    private static let tabsEdge = NSToolbarItem.Identifier("tabsEdge")
    private static let tabsItem = NSToolbarItem.Identifier("tabs")
    private static let headerItem = NSToolbarItem.Identifier("header")
    private static let newTabButton = NSToolbarItem.Identifier("newTab")
    private static let splitRight = NSToolbarItem.Identifier("splitRight")
    private static let splitDown = NSToolbarItem.Identifier("splitDown")
    private static let findButton = NSToolbarItem.Identifier("find")
    private static let panelEdge = NSToolbarItem.Identifier("panelEdge")
    private static let panelButton = NSToolbarItem.Identifier("panel")
    private static let panelSwitch = NSToolbarItem.Identifier("panelSwitch")
    private static let updateButton = NSToolbarItem.Identifier("update")
    private static let lastTabsButton = NSToolbarItem.Identifier("lastTabs")
    private static let usageButton = NSToolbarItem.Identifier("usage")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.tabsEdge, Self.headerItem, .flexibleSpace, Self.splitRight, Self.splitDown, Self.findButton, Self.panelEdge, Self.panelSwitch, Self.panelButton]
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
        case Self.tabsEdge: return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: columns.splitView, dividerIndex: 0)
        case Self.panelEdge: return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: columns.splitView, dividerIndex: 1)
        case Self.splitRight: return button(identifier, "rectangle.split.2x1", String(localized: "Split Right (⌘D)"), #selector(splitRight(_:)))
        case Self.splitDown: return button(identifier, "rectangle.split.1x2", String(localized: "Split Down (⇧⌘D)"), #selector(splitDown(_:)))
        case Self.findButton: return button(identifier, "magnifyingglass", String(localized: "Find (⌘F)"), #selector(showFindBar(_:)))
        case Self.panelButton: return button(identifier, "sidebar.right", String(localized: "Show or Hide Right Panel"), #selector(togglePanel(_:)))
        case Self.panelSwitch:
            // The changes and the links, one group in one glass capsule; the shown view's is selected (design A3, section 4),
            // and the two fold into one while the panel is hidden.
            let names = [String(localized: "Changes Panel (⌘J)"), String(localized: "Links Panel (⇧⌘J)")]
            let item = NSToolbarItemGroup(
                itemIdentifier: identifier,
                images: zip(["plus.forwardslash.minus", "link"], names).map { NSImage(systemSymbolName: $0, accessibilityDescription: $1) ?? NSImage() },
                selectionMode: .selectOne, labels: names, target: self, action: #selector(switchPanel(_:)))
            for (sub, name) in zip(item.subitems, names) { sub.toolTip = name }
            item.controlRepresentation = panel.isCollapsed ? .collapsed : .expanded
            item.selectedIndex = panelSwitchIndex
            return item
        case Self.updateButton:
            return button(identifier, "arrow.down.circle", updateName, #selector(showUpdate(_:)))
        case Self.lastTabsButton:
            // Its action goes to the app, which keeps the tabs; the window pressed is the key one.
            let item = button(identifier, "arrow.counterclockwise.circle", lastTabsName, #selector(AppDelegate.reopenLastTabs(_:)))
            item.target = nil
            return item
        case Self.newTabButton: return button(identifier, "plus", String(localized: "New Tab (⌘T)"), #selector(newTab(_:)))
        case Self.usageButton:
            return button(identifier, "gauge.with.dots.needle.33percent", String(localized: "Usage (⌥⌘J)"), #selector(toggleUsagePanel(_:)))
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
        item.target = self
        item.action = action
        return item
    }

    /// With the tab list hidden (Cmd-B, or its divider dragged to the edge), the tabs and the new tab button go into
    /// the toolbar beside the traffic lights, in place of the window's title, the tabs widening from nothing; shown
    /// again, they fade out and go back.
    @objc private func placeTabs(_ notification: Notification) {
        showPanelSwitch()
        // Nothing was read for the panel while it was collapsed, so one that opens reads what it shows.
        if panelWasCollapsed, !panel.isCollapsed { readPanels() }
        panelWasCollapsed = panel.isCollapsed
        guard let toolbar = window.toolbar else { return }
        let top = columns.splitViewItems[0].isCollapsed
        if top != UserDefaults.standard.bool(forKey: Self.tabsOnTopKey) { UserDefaults.standard.set(top, forKey: Self.tabsOnTopKey) }
        let shown = toolbar.items.contains { $0.itemIdentifier == Self.tabsItem }
        if top, !shown {
            // The usage goes in the toolbar too, at the start of the buttons that the tab list had no room for.
            showUsageButton(config().usagePanel)
            // The tabs take the header's place.
            if let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == Self.headerItem }) { toolbar.removeItem(at: index) }
            toolbar.insertItem(withItemIdentifier: Self.newTabButton, at: 1)
            toolbar.insertItem(withItemIdentifier: Self.tabsItem, at: 1)
        } else if top, tabStrip.alphaValue < 1 {
            // The tab list was hidden again while the tabs faded out.
            tabStrip.animator().alphaValue = 1
        } else if !top, shown, tabStrip.alphaValue == 1 {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Chrome.animation
                self.tabStrip.animator().alphaValue = 0
            }) { [weak self] in
                guard let self, !self.columns.splitViewItems[0].isCollapsed else { return }
                if self.usageInPopover != nil { self.popover?.close() }
                for identifier in [Self.tabsItem, Self.newTabButton, Self.usageButton] {
                    if let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == identifier }) { toolbar.removeItem(at: index) }
                }
                self.tabStrip.alphaValue = 1
                // The header fades in where the tabs faded out.
                self.header.alphaValue = 0
                toolbar.insertItem(withItemIdentifier: Self.headerItem, at: 1)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = Chrome.animation
                    self.header.animator().alphaValue = 1
                }
                self.fitToolbar()
            }
        }
        // The buttons that came or went with the tabs change the room.
        fitToolbar()
        // The terminal keeps its own padding inside the host.
        let edge: CGFloat = top ? Self.topTabsTextInset - Renderer.paddingPoints.horizontal : 0
        if hostEdges[0].constant != edge { hostEdges.forEach { $0.animator().constant = edge } }
    }

    /// The toolbar's update button: the notice, in a sheet under the title bar (#187), the same with the tabs on the side
    /// or along the top. Escape closes it, and Later takes the button away too.
    @objc func showUpdate(_ sender: Any?) {
        guard update.noticed != nil, updateNotice == nil else { return }
        window.contentViewController?.presentAsSheet(UpdateNotice(update))
    }

    /// Shows a popover under the toolbar button (on macOS 13, under the toolbar), or closes the one shown.
    private func togglePopover(under identifier: NSToolbarItem.Identifier, _ content: () -> NSViewController) {
        if let popover, popover.isShown { return popover.close() }
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.eventNumber == closingClick { return }
        guard let item = window.toolbar?.items.first(where: { $0.itemIdentifier == identifier }) else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = content()
        if #available(macOS 14.0, *) {
            popover.show(relativeTo: item)
        } else {
            popover.show(relativeTo: window.contentLayoutRect, of: window.contentView!, preferredEdge: .maxY)
        }
        self.popover = popover
    }

    func popoverWillClose(_ notification: Notification) {
        closingClick = NSApp.currentEvent.flatMap { $0.type == .leftMouseDown ? $0.eventNumber : nil }
    }

    /// The usage in the popover, while it shows.
    private var usageInPopover: UsagePanel? {
        popover?.isShown == true ? popover?.contentViewController?.view as? UsagePanel : nil
    }

    // MARK: Menu actions

    /// Opens a tab to the right of the selected one, in the focused pane's directory.
    @objc func newTab(_ sender: Any?) {
        attempt(StartFailure.newTab) { try openTab(after: tabs[selected].focus) }
    }

    /// Opens a tab as newTab does, but in the folder, and brings the window to the front (a folder opened with upaa).
    func openTab(in folder: String) -> TerminalView? {
        window.makeKeyAndOrderFront(nil)
        return attempt(StartFailure.newTab) { try openTab(after: tabs[selected].focus, in: folder) }
    }

    /// Opens a tab as newTab does, or in the folder of an item of File > New Claude Tab In, and starts Claude Code in it
    /// (#146).
    @objc func newClaudeTab(_ sender: Any?) {
        openClaudeTab(in: (sender as? NSMenuItem)?.representedObject as? String)
    }

    /// File > New Claude Tab In > Choose Folder.
    @objc func chooseClaudeFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.beginSheetModal(for: window) { [weak self] in
            if $0 == .OK, let folder = panel.url?.path { self?.openClaudeTab(in: folder) }
        }
    }

    /// The past sessions as a sheet on this window, leaving out those running; the one picked opens in a new tab (#148).
    func showPastClaudeSessions(running: Set<String>) {
        guard listSheet == nil else { return NSSound.beep() }
        listSheet = PastSessions.show(on: window, running: running, onOpen: { [weak self] in
            self?.openClaudeTab(in: $0.folder, resuming: $0.session)
        }, onClose: { [weak self] in self?.listSheet = nil })
    }

    /// The closed tabs as a sheet on this window; onOpen gets the ids of those chosen (#512).
    func chooseRecentTabs(_ tabs: [ClosedTabs.Tab], onOpen: @escaping (Set<UUID>) -> Void) {
        guard listSheet == nil else { return NSSound.beep() }
        listSheet = RecentTabsList.show(on: window, tabs: tabs, onOpen: onOpen) { [weak self] in self?.listSheet = nil }
    }

    /// Opens a tab in the folder, or else the focused pane's, and starts Claude Code in it, resuming the session if given.
    func openClaudeTab(in folder: String?, resuming session: String? = nil) {
        guard let terminal = attempt(StartFailure.newTab, { try openTab(after: tabs[selected].focus, in: folder) }) else { return }
        terminal.session.write(ClaudeCode.command(resuming: session) + Self.enter)
    }

    /// Opens tabs again, from last time or closed ones: in order after the selected tab, or in place of the only one while
    /// nothing was done in it (#422), or else at the place given, each pane in its folder and each tab with its colors and
    /// splits (#383). Selects the first with a pane that gets the keyboard (#511), or else the first. A pane gets a new
    /// shell below the screen it had, in which nothing is run but its Claude Code. The tabs all show at once, but their
    /// Claude Codes wait for their turns (AppDelegate.resumeNext); tabs with none started yet show faded (#382). With
    /// claude = false, their panes are shells too. Returns how many opened: none after one that cannot. An open one is no
    /// longer among the closed tabs, so that it does not open from there as well.
    @discardableResult
    func reopenTabs(_ kept: some Sequence<[LastPane]>, at place: Int? = nil) -> Int {
        let claude = config().claude
        let blank = place == nil && isBlank ? tabs[0] : nil
        var opened: [Tab] = []
        var shown: Tab?
        var waiting: [(tab: Tab, pane: ObjectIdentifier, resuming: (session: String, cwd: String))] = []
        var failure: Error?
        for tabPanes in kept {
            let tree = PaneTree(tabPanes)
            var panes: [(terminal: TerminalView, kept: LastPane)] = []
            guard let top = tree.view({ pane in
                do {
                    let terminal = try makeTerminal(pane.cwd, pane.screen)
                    panes.append((terminal, pane))
                    return terminal
                } catch {
                    failure = error
                    return nil
                }
            }), let focus = (panes.first { $0.kept.focused } ?? panes.first { $0.kept.session != nil } ?? panes.first)?.terminal
            else { break }
            for pane in panes { watch(pane.terminal) }
            let tab = Tab(focus)
            tab.top = top
            tab.colors = tabPanes[0].colors
            tab.project = tabPanes[0].project
            // Selecting one groups the tabs, which can move those opened before it.
            let next = opened.last.flatMap { last in tabs.firstIndex { $0 === last } }.map { $0 + 1 }
            let wanted = next ?? place ?? selected + 1
            // Among the tabs of its project, so that the projects keep their order.
            let own = groups.groups.first { $0.project == tab.project }?.tabs
            tabs.insert(tab, at: own.map { min(max($0.lowerBound, wanted), $0.upperBound) } ?? wanted)
            opened.append(tab)
            if let id = tabPanes[0].tab.flatMap(UUID.init(uuidString:)) { closed.take(id) }
            select(tab)
            tree.size(top)
            for (terminal, pane) in panes {
                if claude, let session = pane.session { waiting.append((tab, ObjectIdentifier(terminal), (session, pane.cwd))) }
            }
            if shown == nil, tabPanes.contains(where: \.focused) { shown = tab }
        }
        if let failure { onStartFailure?(StartFailure.reopen, failure) } else if opened.isEmpty { NSSound.beep() }
        guard let first = opened.first else { return 0 }
        tabs.removeAll { $0 === blank }
        select(shown ?? first)
        // Not before, as a tab selected starts its own at once, and other windows' may be starting.
        for (tab, pane, resuming) in waiting { tab.resuming[pane] = resuming }
        refresh()
        return opened.count
    }

    /// Types the command that resumes the pane's session from last time into its shell, if it still waits for its turn.
    private func resume(_ pane: TerminalView) {
        guard let resuming = tab(of: pane)?.resuming.removeValue(forKey: ObjectIdentifier(pane)) else { return }
        pane.session.write(ClaudeCode.command(resuming: resuming.session) + Self.enter)
        onResume?()
        refresh()
    }

    /// Resumes the session of the pane that has the window's keyboard, not waiting for its turn.
    private func resumeShown() {
        if selected < tabs.count { resume(tabs[selected].focus) }
    }

    /// Resumes the session of the first pane that waits for its turn, in the selected tab or else among all of them; false
    /// with none there.
    func resumeNext(inSelected: Bool) -> Bool {
        guard let next = (inSelected ? [tabs[selected]] : tabs).lazy.compactMap({ tab in
            ([tab.focus] + tab.panes).first { tab.resuming[ObjectIdentifier($0)] != nil }
        }).first else { return false }
        resume(next)
        return true
    }

    /// Shows the window behind the other, where one was or else slightly below and to the right of the other, without giving
    /// it the keyboard.
    func show(behind other: TabbedWindow, at place: NSRect?) {
        if let place { move(to: place) } else { window.cascade(from: other.window) }
        window.order(.below, relativeTo: other.window.windowNumber)
    }

    /// Where the window is, and its size; nil in full screen, which fills its screen.
    private var frame: NSRect? { window.styleMask.contains(.fullScreen) ? nil : window.frame }

    /// Moves the window to where one was, with its size, unless it is in full screen. Animated if it shows, and there once
    /// this returns.
    func move(to place: NSRect) {
        guard frame != nil else { return }
        window.setFrame(Self.onScreen(place), display: true, animate: window.isVisible)
    }

    /// Gives the window the keyboard, in front of the others.
    func bringForward() {
        window.makeKeyAndOrderFront(nil)
        // It may have had the keyboard before.
        resumeShown()
    }

    /// The panes to keep for the next launch, with their Claude Code sessions, running, as last read, or waiting for
    /// their turn to open again. With waitingOnly, those that wait and the shells beside them.
    func lastPanes(waitingOnly: Bool = false) -> [LastPane] {
        tabs.filter { !waitingOnly || !$0.resuming.isEmpty }.flatMap { tab in
            lastPanes(of: tab, waitingOnly: waitingOnly).map { pane in
                var pane = pane
                pane.focused = tab.panes[pane.index] === tab.focus && tabs.firstIndex { $0 === tab } == selected
                pane.frame = frame
                return pane
            }
        }
    }

    private func lastPanes(of tab: Tab, waitingOnly: Bool = false) -> [LastPane] {
        tab.panes.enumerated().compactMap { index, pane -> LastPane? in
            let id = ObjectIdentifier(pane)
            let running = tab.running(in: pane)?.session
            if waitingOnly, running != nil { return nil }
            guard let cwd = tab.resuming[id]?.cwd ?? pane.session.cwd else { return nil }
            // A zoomed pane's place is among the others.
            let view: NSView = tab.zoom.flatMap { $0.pane === pane ? $0 : nil } ?? pane
            return LastPane(session: tab.resuming[id]?.session ?? running, cwd: cwd, colors: tab.colors,
                            window: number, tab: tab.id.uuidString, index: index,
                            places: PanePlace.way(to: view, in: tab.top), project: tab.project)
        }
    }

    /// Typed after a command for the shell, as the Return key sends it. The shell reads it once it has started.
    static let enter = "\r"

    /// Cmd-Shift-T. Opens the last closed tab again at the place it was kept at, split as it was, with a new shell in each
    /// pane's directory below the screen it had; the programs that ran in it are gone, except Claude Code, whose sessions the
    /// shells resume unless claude = false, the one with the keyboard at once.
    @objc func reopenClosedTab(_ sender: Any?) {
        reopen(nil)
    }

    /// An item of File > Recent Tabs, whose represented object is the tab's id.
    @objc func reopenRecentTab(_ sender: NSMenuItem) {
        reopen(sender.representedObject as? UUID)
    }

    private func reopen(_ id: UUID?) {
        guard let kept = closed.read(id) else { return NSSound.beep() }
        reopenTabs([kept.tab.panesToOpen(with: kept.screens)], at: min(max(kept.tab.index, 0), tabs.count))
        resumeShown()
    }

    /// The window with a close button in front of this one, when it is a panel, such as About upaa or the color picker. A
    /// panel is not a main window, so the menus' commands go on from it to this window.
    private var panelInFront: NSWindow? {
        guard let key = NSApp.keyWindow, key !== window, key.styleMask.contains(.closable) else { return nil }
        return key
    }

    /// Closes the focused pane, and the tab with its last pane, asking first while it runs a program. With a panel in
    /// front, closes that instead.
    @objc func closePane(_ sender: Any?) {
        if let panelInFront { return panelInFront.performClose(sender) }
        let tab = tabs[selected]
        let pane = tab.focus
        ask(closing(tab: pane === tab.top), about: [pane]) { [weak self] in self?.close(pane) }
    }

    /// Cmd-Option-W, as in Ghostty: closes the selected tab with all its panes.
    @objc func closeTab(_ sender: Any?) {
        askToClose(tab: selected)
    }

    /// Closes the tab, asking first while one of its panes runs a program.
    private func askToClose(tab index: Int) {
        let tab = tabs[index]
        ask(closing(tab: true), about: tab.panes) { [weak self] in
            if let self, let index = self.tabs.firstIndex(where: { $0 === tab }) { self.closeTab(at: index) }
        }
    }

    /// The question before closing a pane, or a whole tab when tab is true, named by what goes: the window when it is
    /// the last tab.
    private func closing(tab: Bool) -> String {
        !tab ? String(localized: "Close this pane?")
            : tabs.count > 1 ? String(localized: "Close this tab?") : String(localized: "Close this window?")
    }

    /// Puts a new pane to the right of the focused one.
    @objc func splitRight(_ sender: Any?) {
        attempt(StartFailure.split) { try split(tabs[selected].focus, vertical: true) }
    }

    /// Puts a new pane below the focused one.
    @objc func splitDown(_ sender: Any?) {
        attempt(StartFailure.split) { try split(tabs[selected].focus, vertical: false) }
    }

    @objc func showNextPane(_ sender: Any?) {
        movePane(by: 1)
    }

    @objc func showPreviousPane(_ sender: Any?) {
        movePane(by: -1)
    }

    /// Window > Show Pane Above, Below, Left and Right (Cmd-Option-arrows, #266), past the edge in the item's tag.
    @objc func showPane(_ sender: NSMenuItem) {
        guard let edge = NSRectEdge(rawValue: UInt(sender.tag)), let pane = pane(toward: edge) else { return NSSound.beep() }
        unzoom(tabs[selected])
        window.makeFirstResponder(pane)
    }

    /// Window > Zoom Pane (Shift-Cmd-Return, as in Ghostty): the focused pane fills the tab, or the tab shows its panes
    /// again. As in Ghostty, moving to another pane, a new split and the zoomed pane closing show them again too.
    @objc func toggleZoom(_ sender: Any?) {
        let tab = tabs[selected]
        if tab.zoom != nil {
            unzoom(tab)
        } else if tab.focus.superview is NSSplitView {
            let slot = ZoomSlot(tab.focus)
            replace(tab.focus, with: slot, in: tab)
            tab.zoom = slot
            show(tab)
        } else {
            return NSSound.beep()
        }
        window.makeFirstResponder(tab.focus)
        refresh()
    }

    /// Puts the zoomed pane back in its place among the tab's panes, and shows them.
    private func unzoom(_ tab: Tab) {
        guard let slot = tab.zoom else { return }
        tab.zoom = nil
        replace(slot, with: slot.pane, in: tab)
        tab.top.isHidden = false
    }

    /// Window > Resize Pane > Move Divider (Control-Cmd-arrows, as in Ghostty): moves the divider beside the focused pane
    /// toward the edge in the item's tag, keeping each pane beside it at least smallestPaneShare of the split view.
    @objc func resizePane(_ sender: NSMenuItem) {
        guard let edge = NSRectEdge(rawValue: UInt(sender.tag)), let found = divider(toward: edge) else { return NSSound.beep() }
        let (split, index) = found
        let length = split.isVertical ? split.bounds.width : split.bounds.height
        let before = split.arrangedSubviews[index].frame
        let after = split.arrangedSubviews[index + 1].frame
        let (start, position, end) = split.isVertical ? (before.minX, before.maxX, after.maxX) : (before.minY, before.maxY, after.maxY)
        // A split view is flipped, so up is toward the smaller position, as left is.
        let step = edge == .maxY || edge == .minX ? -Self.resizeStep : Self.resizeStep
        let margin = length * Self.smallestPaneShare
        split.setPosition(min(max(position + step, start + margin), end - margin), ofDividerAt: index)
    }

    /// How far Control-Cmd-arrow moves a divider: Ghostty's default.
    private static let resizeStep: CGFloat = 10
    /// The smallest part of a split view that moving a divider leaves a pane, as Ghostty keeps a split's side.
    private static let smallestPaneShare: CGFloat = 0.1

    /// The divider that moving toward the edge moves, and its index: in the nearest split view around the focused pane
    /// that lays panes out across that edge, the one after the part with the pane, or before it for the last part. As
    /// Ghostty, whose splits hold two parts each, moves the innermost split's.
    private func divider(toward edge: NSRectEdge) -> (NSSplitView, Int)? {
        let tab = tabs[selected]
        let vertical = edge == .minX || edge == .maxX
        var view: NSView = tab.focus
        while view !== tab.top, let split = view.superview as? NSSplitView {
            if split.isVertical == vertical, let index = split.arrangedSubviews.firstIndex(of: view) {
                return (split, min(index, split.arrangedSubviews.count - 2))
            }
            view = split
        }
        return nil
    }

    /// Window > Resize Pane > Make Panes Equal (Control-Cmd-=, as in Ghostty): gives the panes of every split view in the
    /// selected tab the same size.
    @objc func equalizePanes(_ sender: Any?) {
        equalizeAll(tabs[selected].top)
    }

    /// Equalizes the split view and those in it, the outer first, since its sizes set the inner ones'.
    private func equalizeAll(_ view: NSView) {
        guard let split = view as? NSSplitView else { return }
        equalize(split)
        split.arrangedSubviews.forEach(equalizeAll)
    }

    @objc func showNextTab(_ sender: Any?) {
        guard let next = groupsShown.next(after: selected) else { return NSSound.beep() }
        select(next)
    }

    @objc func showPreviousTab(_ sender: Any?) {
        guard let previous = groupsShown.previous(before: selected) else { return NSSound.beep() }
        select(previous)
    }

    /// Cmd-1 to Cmd-9, from the menu item's tag. Cmd-9 is the last tab.
    @objc func showTab(_ sender: NSMenuItem) {
        let shown = groupsShown.shown
        guard let index = sender.tag == 9 ? shown.last : shown.dropFirst(sender.tag - 1).first else { return NSSound.beep() }
        select(index)
    }

    /// The groups as the keys above go through them: they pass over the tabs put away, but nothing is put away along the
    /// top.
    private var groupsShown: TabGroups {
        columns.splitViewItems[0].isCollapsed ? TabGroups(tabs.map(\.project), folded: []) : groups
    }

    /// The toolbar's find button, and Cmd-F while no pane has the keyboard: the focused pane's find bar.
    @objc func showFindBar(_ sender: Any?) {
        tabs[selected].focus.showFindBar(sender)
    }

    /// Cmd-J. Shows the right panel with the changes, or hides it if it shows them, as AppKit animates a split view's
    /// panel.
    @objc func toggleSidePanel(_ sender: Any?) {
        togglePanel(links: false)
    }

    /// Shift-Cmd-J. Shows the right panel with the links, or hides it if it shows them.
    @objc func toggleLinksPanel(_ sender: Any?) {
        togglePanel(links: true)
    }

    /// Option-Cmd-J, and the usage buttons: shows or hides the AI tools' usage, under the tab list, or with the tabs
    /// along the top in a popover under the toolbar's button.
    @objc func toggleUsagePanel(_ sender: Any?) {
        if columns.splitViewItems[0].isCollapsed {
            togglePopover(under: Self.usageButton) {
                let content = NSViewController()
                let usage = UsagePanel(frame: NSRect(origin: .zero, size: NSSize(width: Self.usagePopover.width,
                                                                                  height: Self.usagePopover.maxHeight)),
                                       closable: false)
                usage.onResize = { [weak self, weak content] height in
                    let size = NSSize(width: Self.usagePopover.width, height: min(height, Self.usagePopover.maxHeight))
                    content?.preferredContentSize = size
                    if let popover = self?.popover, popover.contentViewController === content { popover.contentSize = size }
                }
                content.view = usage
                usage.onResize?(usage.contentHeight)
                return content
            }
        } else {
            tabList.toggleUsage()
        }
        readPanels()
    }

    /// The toolbar's panel button, and the ✕ in the panel's heading: hides the panel, or shows it with the view it last had.
    @objc func togglePanel(_ sender: Any?) {
        togglePanel(links: !links.isHidden)
    }

    /// The changes and links buttons: shows that view, or hides the panel if it shows it.
    @objc private func switchPanel(_ sender: NSToolbarItemGroup) {
        togglePanel(links: sender.selectedIndex == 1)
    }

    /// The shown view's button, or with the panel hidden the one that opens it, which the folded button shows.
    private var panelSwitchIndex: Int { links.isHidden ? 0 : 1 }

    /// Selects the shown view's button. With the panel hidden, its divider dragged shut too, the two are folded into
    /// one button with a menu, so the buttons' shape tells whether the panel shows. A group whose representation changes
    /// in place draws its buttons over each other, so it is put in again.
    private func showPanelSwitch() {
        guard let toolbar = window.toolbar,
              let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == Self.panelSwitch }),
              let item = toolbar.items[index] as? NSToolbarItemGroup else { return }
        guard item.controlRepresentation == (panel.isCollapsed ? .collapsed : .expanded) else {
            toolbar.removeItem(at: index)
            return toolbar.insertItem(withItemIdentifier: Self.panelSwitch, at: index)
        }
        item.selectedIndex = panelSwitchIndex
    }

    /// The usage's button, after the flexible space, while the tabs are along the top.
    private func showUsageButton(_ shown: Bool) {
        guard let space = window.toolbar?.items.firstIndex(where: { $0.itemIdentifier == .flexibleSpace }) else { return }
        put(Self.usageButton, shown, at: space + 1)
    }

    /// Takes out the views the config turns off (changes-panel, links-panel, usage-panel), with their buttons, and
    /// puts back those it turns on; their menu items are off with them (validateMenuItem). A panel open on a view
    /// turned off closes at once, not sliding, so the other view does not show in it on the way, and opens next with
    /// the other view, if that is on. The tab list's New Claude Tab button follows claude.
    /// Called with each refresh, so a change to the file comes in without one of its own.
    private func applyPanels() {
        let config = config()
        tabList.hasClaude = config.claude
        let either = config.changesPanel || config.linksPanel
        if links.isHidden ? !config.changesPanel : !config.linksPanel {
            if !panel.isCollapsed { panel.isCollapsed = true }
            if either {
                links.isHidden.toggle()
                changes.isHidden.toggle()
            }
        }
        tabList.hasUsage = config.usagePanel
        if !config.usagePanel, usageInPopover != nil { popover?.close() }
        guard let toolbar = window.toolbar,
              let find = toolbar.items.firstIndex(where: { $0.itemIdentifier == Self.findButton }) else { return }
        let count = toolbar.items.count
        var at = find + 1
        for (identifier, shown) in [(Self.panelEdge, either), (Self.panelSwitch, config.changesPanel && config.linksPanel),
                                    (Self.panelButton, either)] {
            at = put(identifier, shown, at: at)
        }
        showUsageButton(config.usagePanel && toolbar.items.contains { $0.itemIdentifier == Self.tabsItem })
        if toolbar.items.count != count { fitToolbar() }
    }

    /// View > Changes Panel and Links Panel have a checkmark while their view shows, and Usage while it shows under the
    /// tabs, and Zoom Pane while a pane is zoomed; the three are off while the config turns their view off. Reopen Closed Tab is off with none, the items that show another pane
    /// with none there (#274), and those that size or zoom panes without a divider to move. Close Tab
    /// is off with a panel in front.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(closeTab(_:)) { return panelInFront == nil }
        if item.action == #selector(reopenClosedTab(_:)) { return !closed.tabs.isEmpty }
        if item.action == #selector(clearColors(_:)) { return (item.representedObject as? Tab)?.colors != TabColors() }
        if item.action == #selector(showNextPane(_:)) || item.action == #selector(showPreviousPane(_:)) {
            return tabs[selected].panes.count > 1
        }
        if item.action == #selector(showPane(_:)) { return NSRectEdge(rawValue: UInt(item.tag)).flatMap(pane(toward:)) != nil }
        if item.action == #selector(resizePane(_:)) { return NSRectEdge(rawValue: UInt(item.tag)).flatMap(divider(toward:)) != nil }
        if item.action == #selector(equalizePanes(_:)) { return tabs[selected].panes.count > 1 }
        if item.action == #selector(toggleZoom(_:)) {
            item.state = tabs[selected].zoom != nil ? .on : .off
            return tabs[selected].panes.count > 1
        }
        if item.action == #selector(toggleSidePanel(_:)) || item.action == #selector(toggleLinksPanel(_:)) {
            let isLinks = item.action == #selector(toggleLinksPanel(_:))
            let shown = isLinks ? links : changes
            item.state = !panel.isCollapsed && !shown.isHidden ? .on : .off
            return isLinks ? config().linksPanel : config().changesPanel
        }
        if item.action == #selector(toggleUsagePanel(_:)) {
            let shown = columns.splitViewItems[0].isCollapsed ? usageInPopover != nil : tabList.showsUsage
            item.state = shown ? .on : .off
            return config().usagePanel
        }
        return true
    }

    private func togglePanel(links: Bool) {
        let opening = panel.isCollapsed
        let closing = !opening && self.links.isHidden == !links
        if !opening, !closing, let sides = changes.superview {
            // Switching views in the open panel fades one into the other.
            sides.wantsLayer = true
            let fade = CATransition()
            fade.duration = Chrome.animation
            sides.layer?.add(fade, forKey: "switch")
        }
        if !closing {
            self.links.isHidden = !links
            changes.isHidden = links
        }
        if opening || closing {
            // The panes keep their grids while the panel slides (TerminalView.gridHolds).
            let panes = tabs[selected].panes
            panes.forEach { $0.gridHolds += 1 }
            NSAnimationContext.runAnimationGroup({ _ in panel.animator().isCollapsed = closing }) {
                panes.forEach { $0.gridHolds -= 1 }
            }
        }
        showPanelSwitch()
        // A panel that opens reads in placeTabs, and one that closes needs nothing new.
        if !opening, !closing { readPanels() }
    }

    // MARK: Tabs and panes

    /// Follows the pane's title, output, copies, focus and shell. Its shell exiting closes the pane.
    private func watch(_ terminal: TerminalView) {
        terminal.session.onTitle = { [weak self] in self?.refresh(naming: false) }
        terminal.onOutput = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal), tab !== self.tabs[self.selected],
                  tab.unseen == nil, tab.claude == nil else { return }
            tab.unseen = .output
            self.refresh()
        }
        terminal.session.onBell = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal),
                  !tab.bell, !(NSApp.isActive && tab === self.tabs[self.selected]) else { return }
            tab.bell = true
            self.refresh()
            self.onBells?(.bell)
        }
        // A program's notification (#314): the mascot says it in the tab being looked at, the one shown in upaa's key
        // window. Another tab keeps it, with the bell's mark, until the tab is seen, and so does that tab with the
        // mascot off, until a key is pressed in it. With upaa behind other apps it goes to the app as well, for macOS's
        // notifications. A title of the program's own (OSC 777) comes before its words.
        terminal.session.onNotify = { [weak self, weak terminal] title, body in
            let words = [title, body].filter { !$0.isEmpty }.joined(separator: ": ")
            guard let self, let terminal, let tab = self.tab(of: terminal), !words.isEmpty else { return }
            if terminal.session.config?.mascot == true, self.isLookedAt(tab) { return self.say(words) }
            tab.notice = words
            tab.ended = nil
            tab.bell = true
            self.refresh()
            self.onBells?(.bell)
            if !NSApp.isActive { self.onNotice?(self.name(of: tab), words, terminal) }
        }
        // A long command ended (notify-on-command-finish, #496): a tab not looked at says how, in the place of a notification
        // from before, and with upaa behind other apps it goes to the app as well, as a notification does.
        terminal.session.onCommand = { [weak self, weak terminal] end in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            let pane = ObjectIdentifier(terminal)
            if tab.ended?.pane == pane {
                tab.ended = nil
                self.refresh()
            }
            guard let end, self.config().notifyCommandFinish, end.isNews(claude: tab.claude, isLookedAt: self.isLookedAt(tab))
            else { return }
            tab.ended = (pane, end)
            self.refresh()
            if !NSApp.isActive { self.onNotice?(self.name(of: tab), end.notice, terminal) }
        }
        terminal.onKey = { [weak self] in self?.seeBell() }
        // An ssh gives up after a while, so a question of its bounces the Dock's icon too (#563).
        terminal.questions.onChange = { [weak self, weak terminal] in
            self?.refresh()
            if terminal?.questions.current != nil { self?.onBells?(.question) }
        }
        terminal.session.onProgress = { [weak self] in self?.refresh() }
        // What Claude Code says it is doing (#350) changes the tab at once, as readClaude does a few seconds later
        // from its status file.
        terminal.session.onStatus = { [weak self, weak terminal] said in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            let had = tab.claude != nil
            let id = ObjectIdentifier(terminal)
            let last = tab.said[id]
            tab.said[id] = self.config().claude ? ClaudeReport(said) : nil
            let now = tab.status(of: terminal)
            if !had, now != nil { tab.unseen = tab.unseen?.afterClaudeStarts }
            if let now, now.isNews(after: last, file: tab.claudes[id]?.status), !self.isLookedAt(tab) {
                tab.unseen = Unseen(after: tab.unseen, claude: now)
            }
            self.refresh()
        }
        // Nothing else shows that a program's copy arrived, so the mascot says so (#320).
        terminal.session.onCopy = { [weak self] in self?.say(String(localized: "Copied.")) }
        terminal.session.onClipboardRead = { [weak self, weak terminal] in
            if let self, let terminal { self.askClipboardRead(terminal) }
        }
        terminal.onResize = { [weak self] in self?.showSize() }
        terminal.onFocus = { [weak self, weak terminal] in
            guard let self, let terminal, let tab = self.tab(of: terminal) else { return }
            tab.focus = terminal
            self.resume(terminal)
            self.refresh()
            self.readPanels()
        }
        terminal.session.onExit = { [weak self, weak terminal] in
            if let self, let terminal { self.close(terminal) }
        }
    }

    /// A program asks for the clipboard: asks each time, on this window (ClipboardQuestion). A clipboard without text gives
    /// the program an empty one without asking, and so does a window that already shows a sheet, since a queued sheet could
    /// not be taken down (see allow). While the question shows, the tab has the bell's mark and counts in the Dock, whose
    /// icon bounces with upaa behind other apps.
    private func askClipboardRead(_ terminal: TerminalView) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty, let tab = tab(of: terminal),
              window.attachedSheet == nil else {
            return terminal.session.answerClipboardRead(nil)
        }
        let question = ClipboardQuestion(tab: name(of: tab), text: text)
        tab.asksClipboard = true
        refresh()
        onBells?(.bell)
        question.ask(on: window) { [weak self, session = terminal.session] answer in
            session.answerClipboardRead(answer)
            tab.asksClipboard = false
            // The tab may have closed under the question, and the window with it.
            if let self, self.tabs.contains(where: { $0 === tab }) { self.refresh() }
        }
    }

    private func tab(of terminal: TerminalView) -> Tab? {
        tabs.first { $0.panes.contains(terminal) }
    }

    /// Whether the user looks at the tab: it is the one shown in upaa's key window.
    private func isLookedAt(_ tab: Tab) -> Bool {
        NSApp.isActive && window.isKeyWindow && selected < tabs.count && tab === tabs[selected]
    }

    /// What open returns, or nil once the user is told why no pane opened (#586).
    @discardableResult
    private func attempt(_ title: String, _ open: () throws -> TerminalView) -> TerminalView? {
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

    /// Puts a new pane to the right of the pane (or below it), in the given directory or else the pane's, selecting its tab
    /// first, and returns the new pane. Throws a StartFailure.
    func split(_ pane: TerminalView, vertical: Bool, in directory: String? = nil) throws -> TerminalView {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(pane) }) else { throw StartFailure.other }
        let terminal = try makeTerminal(directory ?? tabs[index].directory(of: pane), [])
        let tab = tabs[index]
        if index != selected { select(index) }
        unzoom(tab)
        watch(terminal)
        let parent: NSSplitView
        if let split = pane.superview as? NSSplitView, split.isVertical == vertical {
            parent = split
            parent.insertArrangedSubview(terminal, at: parent.arrangedSubviews.firstIndex(of: pane)! + 1)
        } else {
            parent = PaneSplit(vertical: vertical)
            replace(pane, with: parent, in: tab)
            parent.addArrangedSubview(pane)
            parent.addArrangedSubview(terminal)
        }
        equalize(parent)
        window.makeFirstResponder(terminal)
        return terminal
    }

    /// Gives every pane of the split view the same size.
    private func equalize(_ split: NSSplitView) {
        split.setShares(split.arrangedSubviews.map { _ in 1 })
    }

    /// Puts view where old was: in old's split view, at old's size and with the dividers where they were, or as the tab's
    /// top view. A new split view has no size of its own yet, and AppKit would leave it without one (#466).
    private func replace(_ old: NSView, with view: NSView, in tab: Tab) {
        if let split = old.superview as? NSSplitView {
            let index = split.arrangedSubviews.firstIndex(of: old)!
            let ends = split.arrangedSubviews.dropLast().map { split.isVertical ? $0.frame.maxX : $0.frame.maxY }
            view.frame = old.frame
            old.removeFromSuperview()
            split.insertArrangedSubview(view, at: index)
            for (index, end) in ends.enumerated() { split.setPosition(end, ofDividerAt: index) }
        } else {
            let shown = old.superview != nil
            old.removeFromSuperview()
            tab.top = view
            if shown { show(tab) }
        }
    }

    private func movePane(by step: Int) {
        let tab = tabs[selected]
        let panes = tab.panes
        guard let index = panes.firstIndex(of: tab.focus), panes.count > 1 else { return }
        unzoom(tab)
        window.makeFirstResponder(panes[(index + step + panes.count) % panes.count])
    }

    /// The nearest pane past the focused one's edge (in window coordinates, where up is maxY) that lies beside it across
    /// that edge. A zoomed pane is where it was among the others.
    private func pane(toward edge: NSRectEdge) -> TerminalView? {
        let tab = tabs[selected]
        let place: NSView = tab.zoom ?? tab.focus
        let from = place.convert(place.bounds, to: nil)
        // How far past the edge a pane starts, or nil when it is not past the edge or not beside the focused pane.
        func distance(to frame: NSRect) -> CGFloat? {
            let acrossX = frame.minX < from.maxX && frame.maxX > from.minX
            let acrossY = frame.minY < from.maxY && frame.maxY > from.minY
            switch edge {
            case .minX: return frame.maxX <= from.minX && acrossY ? from.minX - frame.maxX : nil
            case .maxX: return frame.minX >= from.maxX && acrossY ? frame.minX - from.maxX : nil
            case .minY: return frame.maxY <= from.minY && acrossX ? from.minY - frame.maxY : nil
            case .maxY: return frame.minY >= from.maxY && acrossX ? frame.minY - from.maxY : nil
            @unknown default: return nil
            }
        }
        return tab.panes
            .compactMap { pane in distance(to: pane.convert(pane.bounds, to: nil)).map { (pane, $0) } }
            .min { $0.1 < $1.1 }?.0
    }

    /// Closes the pane; a tab's last pane closes the tab, and the last tab closes the window.
    /// A view and its session go away once they leave the window, which ends the shell.
    func close(_ terminal: TerminalView) {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(terminal) }) else { return }
        let tab = tabs[index]
        // Another pane closing leaves the zoomed one as it is, unless it would be the last.
        if terminal === tab.zoom?.pane || tab.panes.count == 2 { unzoom(tab) }
        guard terminal !== tab.top, let split = terminal.superview as? NSSplitView else {
            return closeTab(at: index)
        }
        terminal.removeFromSuperview()
        tab.resuming[ObjectIdentifier(terminal)] = nil
        if split.arrangedSubviews.count == 1, let only = split.arrangedSubviews.first {
            only.removeFromSuperview()
            replace(split, with: only, in: tab)
        } else {
            equalize(split)
        }
        if tab.focus === terminal { tab.focus = tab.panes[0] }
        if index == selected { window.makeFirstResponder(tab.focus) }
        refresh()
    }

    private func closeTab(at index: Int) {
        unzoom(tabs[index])
        keep(tabs[index], at: index)
        // The last one goes with the window, so that it is there for the next launch if upaa ends with it (#422).
        guard tabs.count > 1 else { return window.close() }
        tabs[index].top.removeFromSuperview()
        let current = tabs[selected]
        tabs.remove(at: index)
        // The one after a selected tab that closed, passing over those put away.
        let shown = groupsShown.shown
        select(tabs.firstIndex { $0 === current } ?? shown.first { $0 >= index } ?? shown.last ?? min(index, tabs.count - 1))
    }

    /// Keeps a closing tab for Cmd-Shift-T, with the sessions of its Claude Codes, read while they still run.
    private func keep(_ tab: Tab, at index: Int) {
        if config().claude { tab.claudes = claudes(in: tab) }
        guard let open = asKept(tab) else { return }
        closed.add(id: open.id, title: open.title, index: index, screens: open.screens(), panes: open.panes, pane: open.pane)
    }

    /// The tabs as keepTabs would keep them now, for the launch after a crash (OpenScreens).
    var openTabs: [OpenTab] { isBlank ? [] : tabs.compactMap(asKept) }

    /// A tab whose shell has exited has no directory to open again in, and is not kept. The keyboard goes to the first pane
    /// with a session when it opens again (the focused pane before the others), so that the session starts at once; with
    /// none, to the focused pane.
    private func asKept(_ tab: Tab) -> OpenTab? {
        let panes = lastPanes(of: tab)
        let focused = panes.first { tab.panes[$0.index] === tab.focus }
        guard let pane = ([focused].compactMap { $0 } + panes).first(where: { $0.session != nil }) ?? focused else { return nil }
        return OpenTab(id: tab.id, title: name(of: tab), panes: panes, pane: pane, sessions: tab.panes.map(\.session))
    }

    /// A tab was dragged past so many others in its project, in the tab list or along the top. The tabs can have changed
    /// since the drag began.
    private func moveTab(_ id: UUID, by places: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let own = groups.groups.map(\.tabs).first { $0.contains(from) } ?? tabs.indices
        var order = Array(tabs.indices)
        order.insert(order.remove(at: from), at: min(max(own.lowerBound, from + places), own.upperBound - 1))
        arrange(order)
        refresh()
    }

    /// Puts the tabs in the order, given by their indices.
    private func arrange(_ order: [Int]) {
        let current = tabs[selected]
        tabs = order.map { tabs[$0] }
        selected = tabs.firstIndex { $0 === current }!
    }

    /// Finds the tabs' projects and branches, and puts each project's tabs side by side (TabGroups).
    private func group() {
        let before = tabs.map(\.project)
        for tab in tabs {
            tab.project = project(of: tab)
            // A folder not read yet leaves the last one's, so that the branch does not go and come back.
            let folder = tab.directory(of: tab.focus)
            if folder.map(checkouts.hasRead) != false { tab.checkout = folder.flatMap { checkouts[$0] } }
        }
        // The tab that shows is not put away by going to another project.
        if tabs[selected].project != before[selected] { folded.remove(tabs[selected].project) }
        if config().tabsByProject { arrange(TabGroups.order(of: tabs.map(\.project), before: before)) }
    }

    /// The repository of the first of the tab's folders that is in one, or until they are read, the one it was.
    private func project(of tab: Tab) -> Project? {
        for folder in tab.folders {
            guard checkouts.hasRead(folder) else { return tab.project }
            if let checkout = checkouts[folder] { return checkout.project }
        }
        return nil
    }

    private func select(_ tab: Tab) {
        if let index = tabs.firstIndex(where: { $0 === tab }) { select(index) }
    }

    private func select(_ index: Int) {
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
    private func show(_ tab: Tab) {
        host.subviews.forEach { $0.removeFromSuperview() }
        // A zoomed pane goes over the others, which stay laid out under it, hidden.
        tab.top.isHidden = tab.zoom != nil
        let views: [NSView?] = [tab.top, tab.zoom?.pane]
        for view in views.compactMap({ $0 }) {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = []
            host.addSubview(view)
        }
        // A new tab is laid out and fitted now rather than at the window's next layout, so it never shows without its
        // grid, and its shell, started at the config's size, is resized at once (#166).
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        for pane in terminals(in: tab.top) where pane.gridSize == (0, 0) { pane.fitGrid() }
    }

    // MARK: The upaa command (RemoteControl)

    /// A pane with its tab's place, whether it has the keyboard, its directory as the tabs show it, and what its Claude
    /// Code is doing.
    typealias PaneEntry = (pane: TerminalView, tab: Int, focused: Bool, directory: String?, claude: ClaudeStatus?)

    /// Every pane, left to right in each tab.
    var panes: [PaneEntry] {
        var panes: [PaneEntry] = []
        for (index, tab) in tabs.enumerated() {
            for pane in tab.panes {
                panes.append((pane: pane, tab: index, focused: window.isKeyWindow && index == selected && pane === tab.focus,
                              directory: tab.directory(of: pane), claude: tab.state(of: pane)))
            }
        }
        return panes
    }

    func contains(_ pane: TerminalView) -> Bool {
        tab(of: pane) != nil
    }

    /// Changes the colors of the pane's tab (#302).
    func paint(_ pane: TerminalView, _ change: (inout TabColors) -> Void) {
        guard let tab = tab(of: pane) else { return }
        change(&tab.colors)
        refresh()
    }

    /// Selects the pane's tab and gives the pane the keyboard.
    func focus(_ pane: TerminalView) {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(pane) }) else { return }
        if pane !== tabs[index].focus { unzoom(tabs[index]) }
        tabs[index].focus = pane
        select(index)
        window.makeKeyAndOrderFront(nil)
    }

    /// Whether the upaa command may read, type into or close the pane, as its tab is set: at once when the tab allows or
    /// denies it, otherwise from a sheet that asks, Deny by default, on the window brought to the front, as it may be
    /// behind others. nil when the window already shows a sheet, since a sheet queued behind it could not be taken down
    /// when the command goes away. The sheet shows the text that the command would type, if any, line by line. Returns what
    /// takes the sheet down.
    func allow(_ pane: TerminalView, _ question: String, detail: String, typing text: String? = nil,
               answer: @escaping (Bool?) -> Void) -> (() -> Void)?
    {
        switch tab(of: pane)?.access {
        case .allow: answer(true)
        case .ask where window.attachedSheet != nil: answer(nil)
        case .ask:
            let alert = NSAlert()
            alert.messageText = question
            alert.informativeText = detail
            if let text { alert.accessoryView = TypedLinesView(TypedLines(text, keepsNewlines: true)) }
            alert.addButton(withTitle: String(localized: "Deny"))
            alert.addButton(withTitle: String(localized: "Allow"))
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: window) { answer($0 == .alertSecondButtonReturn) }
            return { [weak self] in
                if alert.window.sheetParent != nil { self?.window.endSheet(alert.window, returnCode: .cancel) }
            }
        case .deny, nil: answer(false)
        }
        return nil
    }

    /// The tab's menu, in the tab list and along the top: the tab's colors (#302), a row of swatches for the name and
    /// one for the background, and whether the upaa command may read, type into and close the tab's panes, which starts
    /// at Ask Each Time and is not kept.
    func fillMenu(_ menu: NSMenu, tab index: Int) {
        let tab = tabs[index]
        let colors = NSMenu()
        let parts: [(String, WritableKeyPath<TabColors, TabColor?>)] = [
            (String(localized: "Text"), \.text), (String(localized: "Background"), \.background),
        ]
        for (title, part) in parts {
            let item = NSMenuItem()
            item.view = SwatchRow(title, chosen: tab.colors[keyPath: part]) { [weak self] color in
                tab.colors[keyPath: part] = color
                self?.refresh()
            }
            colors.addItem(item)
        }
        colors.addItem(.separator())
        let clear = colors.addItem(withTitle: String(localized: "Clear Color"), action: #selector(clearColors(_:)),
                                   keyEquivalent: "")
        clear.target = self
        clear.representedObject = tab
        menu.addItem(withTitle: String(localized: "Tab Color"), action: nil, keyEquivalent: "").submenu = colors
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Remote Control"), action: nil, keyEquivalent: "")
        let choices: [(RemoteAccess, String)] = [
            (.allow, String(localized: "Allow")), (.ask, String(localized: "Ask Each Time")), (.deny, String(localized: "Deny")),
        ]
        for (access, title) in choices {
            let item = menu.addItem(withTitle: title, action: #selector(setAccess(_:)), keyEquivalent: "")
            item.target = self
            item.tag = access.rawValue
            item.representedObject = tab
            item.state = tab.access == access ? .on : .off
            item.indentationLevel = 1
        }
    }

    @objc private func setAccess(_ item: NSMenuItem) {
        (item.representedObject as? Tab)?.access = RemoteAccess(rawValue: item.tag) ?? .ask
    }

    @objc private func clearColors(_ item: NSMenuItem) {
        (item.representedObject as? Tab)?.colors = TabColors()
        refresh()
    }

    /// Reads the repository and branch of every pane's folder, for the tabs and the header; the git state of the focused
    /// pane's, for the panel while it shows; and what every pane printed, for the links. A pane in a tab not shown is read
    /// too, so each link has the time it came.
    private func readPanels() {
        if config().linksPanel {
            for pane in tabs.flatMap(\.panes) { pane.session.readLinks { [weak self] in self?.showLinks() } }
            showLinks()
        }
        // Also behind other windows, so that the tabs do not change places once this one comes to the front.
        checkouts.read(Set(tabs.flatMap(\.folders)))
        guard window.occlusionState.contains(.visible) else { return }
        if !panel.isCollapsed {
            if !links.isHidden { links.readPullRequests() }
            if !changes.isHidden { changes.refresh(directory: tabs[selected].directory(of: tabs[selected].focus)) }
        }
        tabList.readUsage()
        usageInPopover?.refresh()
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

    /// The selected tab's links, newest first. One printed in two panes is listed once, from when it first came.
    private func showLinks() {
        guard selected < tabs.count else { return }
        var listed = Set<String>()
        let shown = tabs[selected].panes.flatMap(\.session.links).sorted { $0.seen < $1.seen }
            .filter { listed.insert($0.address).inserted }.reversed()
        links.show(Array(shown))
    }

    // MARK: Layout

    /// Brings the tab list, the panes and the window's title up to date. A new title from a program leaves the window's and
    /// the tabs' projects (naming) to the next one, readInterval later at most: setting the window's took over a third of
    /// the CPU a title cost, and Claude Code changes its title several times a second as it works (#377).
    func refresh(naming: Bool = true) {
        followWaits(now: Date())
        if naming { group() }
        let groups = self.groups.groups
        let tab = tabs[selected]
        let titles = tabs.map(name(of:))
        // The title still names the window in the Window menu and Mission Control; the header shows it.
        if naming { window.title = titles[selected] }
        header.show(name: titles[selected], place: place(of: tab), branch: tab.checkout?.branch, waiting: waiting(in: tab))
        tabList.show(zip(titles, tabs).map {
            let (lead, rest) = detail(of: $1, grouped: !groups.isEmpty)
            return TabList.Item(id: $1.id, title: $0, lead: lead, detail: rest, dot: dot(of: $1),
                                waiting: $1.claude == .asking, bell: $1.rings, colors: $1.colors, notice: $1.notice,
                                ended: $1.ended?.command, progress: $1.progress, opening: $1.opening != nil)
        }, groups: groups, selected: selected)
        tabStrip.show(zip(tabs, titles).map {
            (id: $0.id, title: $1, dot: dot(of: $0), waiting: $0.claude == .asking, bell: $0.rings,
             colors: $0.colors, progress: $0.progress, opening: $0.opening != nil, project: groups.isEmpty ? nil : $0.project)
        }, selected: selected)
        changes.claude = tab.asked.flatMap(tab.status(of:))

        // A split or a closed pane can change which panes are along the top.
        host.needsLayout = true
        let panes = tab.panes
        for pane in panes {
            // One that asks is not faded, or its question would look as if it could not be answered.
            let stands = panes.count == 1 || pane === tab.focus || pane.questions.current != nil
            pane.alphaValue = stands ? 1 : Chrome.inactivePaneAlpha
        }
        // One mascot in the window, whatever its tabs and splits (#144): in each tab's last pane, or its zoomed one, at
        // the window's bottom-right corner, where a single pane has it. The hidden tabs keep theirs, so a switch does
        // not greet.
        for other in tabs {
            let tabPanes = other.panes
            let corner = other.zoom?.pane ?? tabPanes.last
            for pane in tabPanes { pane.setMascot(pane.session.config?.mascot == true && pane === corner) }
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

    private func showSize() {
        guard selected < tabs.count else { return }
        let size = tabs[selected].focus.gridSize
        sizeLabel.stringValue = "\(size.cols)×\(size.rows)"
    }

    /// The shell the panes start, as the footer and the tab list name it.
    private static let shell =
        ProcessInfo.processInfo.environment["SHELL"].map { ($0 as NSString).lastPathComponent } ?? "sh"

    /// The title the focused pane's program set, or else the name of the program, as in the tab list's second line; the
    /// folder's name while the tab waits to open a session from last time.
    private func name(of tab: Tab) -> String {
        tab.opening.map { ($0 as NSString).lastPathComponent }
            ?? tab.focus.session.title ?? tab.focus.session.running.flatMap { $0.isEmpty ? nil : $0 } ?? "upaa"
    }

    /// The tab list's second line: the focused pane's directory and the program running in it, or its shell while
    /// the shell waits for input. With Claude Code in the tab, what it is doing and then the directory (A3, 2); what it
    /// is doing is the lead, which the list shortens last (#235). With the tabs grouped by project (#489), the branch is in
    /// the directory's place, unless the pane is in another repository or on no branch. While the tab waits to open a
    /// session from last time, that it opens soon and the session's folder.
    private func detail(of tab: Tab, grouped: Bool) -> (lead: String, rest: String) {
        let separator = " · "
        if let folder = tab.opening { return (String(localized: "Opens soon") + separator, Chrome.place(folder)) }
        // Under its project's heading the branch says more than the folder.
        let branch = grouped && tab.checkout?.project == tab.project ? tab.checkout?.branch : nil
        let folder = branch ?? place(of: tab)
        let claude: String? = switch tab.claude {
        case .working?: String(localized: "Claude is working")
        case .asking?: Self.asking(tab.asking?.need)
        case .idle?: "Claude"
        case nil: nil
        }
        guard let claude else {
            let parts = [folder, tab.focus.session.running ?? Self.shell]
            return ("", parts.filter { !$0.isEmpty }.joined(separator: separator))
        }
        return (folder.isEmpty ? claude : claude + separator, folder)
    }

    /// What the tab list says of a Claude Code that waits for the user: what for, when it said (#350).
    private static func asking(_ need: ClaudeReport.Need?) -> String {
        switch need {
        case .permission?: String(localized: "Claude wants permission")
        case .answer?: String(localized: "Claude has a question")
        case .login?: String(localized: "Claude needs a login")
        case .ssh?: String(localized: "ssh has a question")
        case .unsaid?, nil: String(localized: "Claude is waiting")
        }
    }

    /// The header's capsule while the tab's Claude Code waits for the user, nil otherwise: as the tab list says it, or,
    /// with the line Claude Code said, what for in short and the line (#350, design 2).
    private func waiting(in tab: Tab) -> (words: String, line: String)? {
        guard tab.claude == .asking else { return nil }
        guard let said = tab.asking, !said.message.isEmpty else { return (Self.asking(tab.asking?.need), "") }
        return (said.need.words, said.message)
    }

    /// What the tab list's dot says to VoiceOver: why the tab has it (#169), nil without one. A Claude Code that waits
    /// for the user has it while it waits, even in the selected tab (#233). Claude Code that has gone back to work
    /// since it finished still finished a turn that was not seen. A bell not seen yet comes before output, and the
    /// dot is a bell then (#270); with a program's notification, it says the notification (#314). A question about the
    /// clipboard that shows comes before those (#356), and how a long command ended after them.
    private func dot(of tab: Tab) -> String? {
        if tab.claude == .asking {
            return tab.asking?.need == .ssh ? Self.asking(.ssh) : String(localized: "Claude is waiting")
        }
        if tab.asksClipboard { return String(localized: "A program asks to read the clipboard") }
        if tab.bell { return tab.notice ?? String(localized: "Bell") }
        return tab.ended?.command.line ?? tab.unseen?.words
    }

    /// A Claude Code tab gets the dot once its turn ends, or it starts to ask for an answer, while it is not looked at,
    /// not for its output (watch), so the output before Claude Code was first read does not count. With Claude Code in
    /// several panes, any one's change counts, even while another works. With claude = false none is read, so the
    /// tabs show no Claude Code, keep no session and follow the shells' directories.
    private func readClaude() {
        guard config().claude else {
            for tab in tabs {
                tab.claudes = [:]
                tab.said = [:]
            }
            return
        }
        for tab in tabs {
            let now = claudes(in: tab)
            if tab.claude == nil, !now.isEmpty { tab.unseen = tab.unseen?.afterClaudeStarts }
            // A pane whose Claude Code says what it is doing had its change counted when it said it.
            for (id, claude) in now where !isLookedAt(tab) && tab.said[id] == nil
                && claude.status.isNews(after: nil, file: tab.claudes[id]?.status) {
                tab.unseen = Unseen(after: tab.unseen, claude: claude.status)
            }
            tab.claudes = now
        }
    }

    /// The Claude Codes running in the tab's panes now.
    private func claudes(in tab: Tab) -> [ObjectIdentifier: ClaudeCode] {
        Dictionary(uniqueKeysWithValues: tab.panes.compactMap { pane in
            let id = ObjectIdentifier(pane)
            return pane.session.foreground.flatMap { ClaudeCode(pid: $0, after: tab.claudes[id]) }.map { (id, $0) }
        })
    }

    /// A program that ended without taking its progress off leaves it in the terminal (libghostty-vt keeps it until a
    /// reset), so it goes once the pane's shell is back at its prompt (#314). So does what Claude Code said it was doing
    /// (#350), which upaa's startup files take off at the prompt, but bash's does not. On the far side of ssh, one that was
    /// killed or cut off says nothing, so the silence of one at work is followed (#410), without the time the Mac slept.
    private func endReports() {
        let now = ProcessInfo.processInfo.systemUptime
        for tab in tabs {
            for pane in tab.panes where pane.session.foreground == nil {
                pane.session.progress = nil
                tab.said[ObjectIdentifier(pane)] = nil
            }
            let panes = Set(tab.panes.map(ObjectIdentifier.init))
            tab.said = tab.said.filter { panes.contains($0.key) }
            for pane in tab.panes {
                tab.said[ObjectIdentifier(pane)]?.follow(received: pane.session.received, now: now)
            }
        }
    }

    /// The focused pane's directory, with ~ for home.
    private func place(of tab: Tab) -> String {
        Chrome.place(tab.directory(of: tab.focus) ?? "")
    }
}

/// Holds the selected tab's view and gives it all of its own size each time it is laid out. The host runs up under
/// the toolbar, so the panes along its top keep their text below the toolbar.
private final class Host: NSView {
    override func layout() {
        super.layout()
        // The window's layout rect is the part that no toolbar covers.
        let covered = window.map { max(0, bounds.maxY - convert($0.contentLayoutRect, from: nil).maxY) } ?? 0
        for view in subviews {
            view.frame = bounds
            view.layoutSubtreeIfNeeded()
            for pane in terminals(in: view) {
                let touchesTop = abs(pane.convert(pane.bounds, to: self).maxY - bounds.maxY) < 1
                pane.topInset = touchesTop ? covered : 0
            }
        }
    }
}

/// The split between a tab's panes (A3, 6): a line of the design's color, kept below the toolbar, and short of the
/// ends of the panes beside it.
final class PaneSplit: NSSplitView {
    /// How far a line between panes side by side stops short of their top and bottom (A3, 6).
    private static let lineInset: CGFloat = 6

    convenience init(vertical: Bool) {
        self.init(frame: .zero)
        isVertical = vertical
        dividerStyle = .thin
    }

    override var dividerColor: NSColor { Chrome.line }

    override func drawDivider(in rect: NSRect) {
        var line = rect
        if isVertical, let window {
            // The part of the window that no toolbar covers.
            line = rect.intersection(convert(window.contentLayoutRect, from: nil)).insetBy(dx: 0, dy: Self.lineInset)
        }
        guard !line.isEmpty else { return }
        dividerColor.setFill()
        line.fill()
    }
}

/// Holds a zoomed pane's place in its split view while the pane fills the tab (TabbedWindow.toggleZoom).
private final class ZoomSlot: NSView {
    let pane: TerminalView

    init(_ pane: TerminalView) {
        self.pane = pane
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

/// The terminals in a tab's view, from left to right and top to bottom; a zoomed pane where it was.
private func terminals(in view: NSView) -> [TerminalView] {
    if let terminal = view as? TerminalView { return [terminal] }
    if let slot = view as? ZoomSlot { return [slot.pane] }
    return (view as? NSSplitView)?.arrangedSubviews.flatMap(terminals(in:)) ?? []
}
