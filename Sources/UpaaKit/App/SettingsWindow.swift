import AppKit

/// The Settings window (Cmd-,), option A of #119: a sidebar with the pages (General, Font, Colors, Window), the chosen
/// page, and along the bottom where the settings are saved and buttons that restore the defaults and open the file. As
/// in other Mac apps' settings, a change takes effect as soon as it is made: it is written to the config file, whose
/// change reaches the windows and comes back here (show).
final class SettingsWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    /// Writes a setting to the config file: Config.save's key, values and palette entry.
    let save: (_ key: String, _ values: [String], _ entry: Int?) -> Void
    private(set) var config: Config
    private var problems: [(key: String, text: String)] = []
    private var page = Page.general
    private let sidebar = NSTableView()
    private let heading = NSTextField(labelWithString: "")
    private let pageScroll = NSScrollView()
    private var pages: [Page: NSView] = [:]
    /// The top of each page: what could not be used of its settings. Hidden when there is none.
    var banners: [Page: (row: NSView, text: NSTextField)] = [:]
    /// The colors shown are the ones for light or dark mode, whichever the window is in, so a switch shows them again.
    private var appearance: NSKeyValueObservation?

    /// The app's language, each item's represented object its code; "" follows the Mac's.
    let languageButton = NSPopUpButton()
    /// Light or dark mode for the app, or the Mac's, in that order (appearanceChoices).
    let appearanceControl = NSSegmentedControl(
        labels: [String(localized: "System"), String(localized: "Light"), String(localized: "Dark")], trackingMode: .selectOne,
        target: nil, action: nil)
    let mascotSwitch = NSSwitch()
    let chimeSwitch = NSSwitch()
    /// What the hourly bubble says, which leaves out Claude while upaa does not work with it.
    let chimeDetail = NSTextField(wrappingLabelWithString: "")
    let updateSwitch = NSSwitch()
    let commandFinishSwitch = NSSwitch()
    /// The panels a window has, whether upaa works with Claude Code and keeps the Mac awake while it works, whether it
    /// uses macOS's notifications, whether a password asked for turns on Secure Keyboard Entry, whether the tabs are
    /// grouped by project, whether a command's output has the button for Claude Code, and whether an ssh's old key is told of:
    /// each switch's key in the file, and the setting it shows.
    let featureSwitches: [(key: String, setting: KeyPath<Config, Bool>, control: NSSwitch)] =
        [("changes-panel", \.changesPanel, NSSwitch()), ("links-panel", \.linksPanel, NSSwitch()),
         ("usage-panel", \.usagePanel, NSSwitch()), ("claude", \.claude, NSSwitch()),
         ("claude-keep-awake", \.claudeKeepAwake, NSSwitch()), ("notifications", \.notifications, NSSwitch()),
         ("macos-auto-secure-input", \.autoSecureInput, NSSwitch()), ("tabs-by-project", \.tabsByProject, NSSwitch()),
         ("claude-output-button", \.claudeOutputButton, NSSwitch()), ("ssh-key-warning", \.sshKeyWarning, NSSwitch())]
    func featureSwitch(_ key: String) -> NSSwitch { featureSwitches.first { $0.key == key }!.control }
    /// How many days closed tabs are kept, each item's tag; 0 until upaa quits.
    let retentionButton = NSPopUpButton()
    /// The app the Changes panel opens files in, each item's represented object its bundle identifier; "" the default app.
    let editorButton = NSPopUpButton()

    let preview = NSTextField(wrappingLabelWithString: "")
    let previewBox = Fill(.clear, cornerRadius: SettingsWindow.boxRadius)
    let fontButton = FontPicker()
    let sizeField = NSTextField()
    let sizeStepper = NSStepper()
    /// One row per fallback: a grip that drags it, its place, a menu of every family and a button that removes it.
    let fallbacks = SettingsRows(views: [])
    let families = NSFontManager.shared.availableFontFamilies

    let colorMode = NSSegmentedControl(
        labels: [String(localized: "Follow Light and Dark"), String(localized: "Choose")], trackingMode: .selectOne,
        target: nil, action: nil)
    let foregroundWell = NSColorWell()
    let backgroundWell = NSColorWell()
    /// background-opacity and background-gradient, each with its percentage beside it.
    let opacity = (slider: NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil), label: NSTextField(labelWithString: ""))
    let gradient = (slider: NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil), label: NSTextField(labelWithString: ""))
    let paletteWells = (0..<SettingsWindow.paletteShown).map { _ in NSColorWell() }

    let widthField = NSTextField()
    let widthStepper = NSStepper()
    let heightField = NSTextField()
    let heightStepper = NSStepper()

    /// One row per trusted domain, with a button that stops trusting it; its tag is the domain's place in the list.
    let trustedRows = SettingsRows(views: [])
    /// Stop Trusting All…, which does nothing while no domain is trusted.
    let stopTrusting = NSButton(title: String(localized: "Stop Trusting All…"), target: nil, action: nil)

    /// The window's size and parts (A3-style mockup of #119): the sidebar, the page's heading, its margins, the
    /// bottom bar, and the space inside a row. Licenses is laid out with them too.
    static let size = NSSize(width: 720, height: 540)
    /// Settings can be made larger, and as low as this, with a few rows of the page still in view. The width is the least
    /// too: a row's name and control are laid out for it.
    private static let minHeight: CGFloat = 320
    /// The name the window's frame is kept under, for its size.
    static let frameName = "settings"
    static let sidebarWidth: CGFloat = 196
    static let sidebarRowHeight: CGFloat = 30
    private static let sidebarSymbolSize: CGFloat = 14
    static let headingSize: CGFloat = 15
    static let headingHeight: CGFloat = 52
    static let margin: CGFloat = 20
    static let footerHeight: CGFloat = 44
    static let spacing: CGFloat = 8
    /// The space between the bottom bar's sentence and the config file's place, one space's width.
    private static let noteSpacing: CGFloat = 3
    /// The palette's entries shown, the 16 that programs name most (the rest are written in the file), in rows of 8.
    private static let paletteShown = 16
    /// NSFontManager's weight for a regular face, from its scale of 0 to 15.
    static let regularWeight = 5

    /// save writes a change to the config file.
    init(config: Config, problems: [(key: String, text: String)],
         save: @escaping (_ key: String, _ values: [String], _ entry: Int?) -> Void) {
        self.config = config
        self.save = save
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.contentMinSize = NSSize(width: Self.size.width, height: Self.minHeight)
        // The green button zooms it. A window that can be sized would go full screen, which is for the terminals.
        window.collectionBehavior = .fullScreenAuxiliary
        window.title = String(localized: "Settings")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: Self.controller(makeSidebar()))
        side.canCollapse = false
        side.minimumThickness = Self.sidebarWidth
        side.maximumThickness = Self.sidebarWidth
        split.addSplitViewItem(side)
        split.addSplitViewItem(NSSplitViewItem(viewController: Self.controller(makeDetail())))
        window.contentViewController = split
        window.setContentSize(Self.size)

        pages = [.general: makeGeneral(), .font: makeFont(), .colors: makeColors(), .window: makeWindow(), .links: makeLinks()]
        show(config: config, problems: problems)
        // Opens on the page of the first setting that could not be used, as the footer's warning opens Settings.
        select(problems.first.map { Page.of($0.key) } ?? .general)
        // At the size it was given last, also in an earlier launch, or smaller where the screen has no room for that.
        window.setFrameUsingName(Self.frameName)
        WindowFrame.keepOnScreen(window)
        window.center()
        // From here on, so that a size made to fit a small screen does not take the place of the one it was given.
        window.delegate = self
        appearance = window.observe(\.effectiveAppearance) { [weak self] _, _ in
            self?.showColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func windowDidResize(_ notification: Notification) {
        window?.saveFrame(usingName: Self.frameName)
    }

    static func controller(_ view: NSView) -> NSViewController {
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    /// Shows the settings and what could not be used, as when the config file was changed by hand.
    func show(config: Config, problems: [(key: String, text: String)]) {
        self.config = config
        self.problems = problems
        for (page, banner) in banners {
            let texts = problems.filter { Page.of($0.key) == page }.map(\.text)
            banner.text.stringValue = texts.joined(separator: "\n")
            banner.row.isHidden = texts.isEmpty
        }
        sidebar.reloadData()
        sidebar.selectRowIndexes([page.rawValue], byExtendingSelection: false)

        showGeneral()
        showFont()
        showColorSettings()
        showWindowSize()
        showTrustedDomains()
        showColors()
    }

    // MARK: The sidebar and the page

    private func makeSidebar() -> NSView {
        let column = NSTableColumn()
        sidebar.addTableColumn(column)
        sidebar.headerView = nil
        sidebar.style = .sourceList
        sidebar.rowHeight = Self.sidebarRowHeight
        sidebar.dataSource = self
        sidebar.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = sidebar
        scroll.drawsBackground = false
        return scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { Page.allCases.count }

    /// A page's symbol and name, and a warning sign while something on it could not be used.
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let page = Page(rawValue: row) else { return nil }
        let symbol = NSImageView(image: NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)!)
        symbol.symbolConfiguration = .init(pointSize: Self.sidebarSymbolSize, weight: .regular)
        var views: [NSView] = [symbol, NSTextField(labelWithString: page.name), NSView()]
        if problems.contains(where: { Page.of($0.key) == page }) {
            let warning = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                                                     accessibilityDescription: String(localized: "Problem"))!)
            warning.contentTintColor = Chrome.warning
            views.append(warning)
        }
        let cell = NSStackView(views: views)
        cell.spacing = Self.spacing
        return cell
    }

    /// The chosen page shows in a gray pill, as the window's tab list does, not in the accent color.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { GrayRow() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let page = Page(rawValue: sidebar.selectedRow), page != self.page || pageScroll.documentView == nil else { return }
        select(page)
    }

    private func select(_ page: Page) {
        self.page = page
        sidebar.selectRowIndexes([page.rawValue], byExtendingSelection: false)
        heading.stringValue = page.name
        guard let view = pages[page] else { return }
        pageScroll.documentView = view
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalTo: pageScroll.contentView.widthAnchor),
            view.topAnchor.constraint(equalTo: pageScroll.contentView.topAnchor),
            view.leadingAnchor.constraint(equalTo: pageScroll.contentView.leadingAnchor),
        ])
    }

    /// The heading, the page under it, and the bottom bar: that changes take effect at once and where they are saved,
    /// and buttons that restore the defaults and open the file.
    private func makeDetail() -> NSView {
        heading.font = .systemFont(ofSize: Self.headingSize, weight: .semibold)
        pageScroll.drawsBackground = false
        pageScroll.hasVerticalScroller = true
        pageScroll.autohidesScrollers = true

        let saved = (Config.fileURL.path as NSString).abbreviatingWithTildeInPath
        // The sentence stays whole; where the bar is narrow, the file's place is shortened instead.
        let sentence = Chrome.label(String(localized: "Changes take effect right away ·"), size: Chrome.smallText,
                                    color: .secondaryLabelColor)
        sentence.setContentCompressionResistancePriority(.required, for: .horizontal)
        let place = Chrome.label(saved, size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
        place.lineBreakMode = .byTruncatingTail
        let note = NSStackView(views: [sentence, place])
        note.spacing = Self.noteSpacing
        let open = NSButton(title: String(localized: "Open Config File"), target: self, action: #selector(openFile(_:)))
        open.controlSize = .small
        let restore = NSButton(title: String(localized: "Restore Defaults…"), target: self, action: #selector(restoreDefaults(_:)))
        restore.controlSize = .small
        let footer = NSStackView(views: [note, NSView(), restore, open])
        footer.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: 0, right: Self.margin)
        let line = NSBox()
        line.boxType = .separator

        let top = NSStackView(views: [heading])
        top.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: 0, right: Self.margin)
        let detail = NSStackView(views: [top, pageScroll, line, footer])
        detail.orientation = .vertical
        detail.distribution = .fill
        detail.spacing = 0
        pageScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        for view in [top, pageScroll, line, footer] { view.widthAnchor.constraint(equalTo: detail.widthAnchor).isActive = true }
        NSLayoutConstraint.activate([
            top.heightAnchor.constraint(equalToConstant: Self.headingHeight),
            footer.heightAnchor.constraint(equalToConstant: Self.footerHeight),
        ])
        return detail
    }

    // MARK: The file

    /// Restore Defaults…: asks whether to restore the page shown or every page, then takes the lines of those pages'
    /// settings out of the config file, after keeping a copy of it (Config.restore), so that each is the default again.
    /// The file's change reaches the windows and comes back here, as when it is changed by hand.
    @objc private func restoreDefaults(_ sender: Any?) {
        guard let window else { return }
        let folder = (Config.fileURL.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let alert = NSAlert()
        alert.messageText = String(localized: "Restore the \(page.name) settings to their defaults?")
        alert.informativeText = String(localized: """
            Restore All does this for every page. Their lines are taken out of the config file, and a copy of the file \
            as it was is kept in \(folder).
            """)
        alert.addButton(withTitle: String(localized: "Restore This Page"))
        alert.addButton(withTitle: String(localized: "Restore All"))
        // NSAlert gives Escape only to a button titled Cancel in English.
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        let page = page
        alert.beginSheetModal(for: window) { response in
            guard response != .alertThirdButtonReturn else { return }
            let pages = response == .alertSecondButtonReturn ? Page.allCases : [page]
            do {
                try Config.restore(Set(pages.flatMap(\.keys)))
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    /// Opens the config file in the Mac's editor for plain text, making it first if there is none.
    @objc func openFile(_ sender: Any?) {
        do {
            Editor.openAsText(try Config.ensureFile())
        } catch {
            if let window { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }
}
