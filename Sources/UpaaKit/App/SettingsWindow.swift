import AppKit
import UniformTypeIdentifiers

/// The Settings window (Cmd-,), option A of #119: a sidebar with the pages (General, Font, Colors, Window), the chosen
/// page, and along the bottom where the settings are saved and buttons that restore the defaults and open the file. As
/// in other Mac apps' settings, a change takes effect as soon as it is made: it is written to the config file, whose
/// change reaches the windows and comes back here (show).
final class SettingsWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    /// A page: its name and symbol in the sidebar, and the config keys it sets, whose unreadable lines show at its top.
    private enum Page: Int, CaseIterable {
        case general, font, colors, window, links

        var name: String {
            switch self {
            case .general: return String(localized: "General")
            case .font: return String(localized: "Font")
            case .colors: return String(localized: "Colors")
            case .window: return String(localized: "Window")
            case .links: return String(localized: "Links")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .font: return "textformat"
            case .colors: return "paintpalette"
            case .window: return "macwindow"
            case .links: return "link"
            }
        }

        var keys: Set<String> {
            switch self {
            case .general:
                return ["language", "appearance", "mascot", "mascot-chime", "notifications", "macos-auto-secure-input",
                        "changes-panel", "links-panel", "usage-panel", "claude", "claude-keep-awake",
                        "auto-update", "closed-tab-retention", "editor"]
            case .font: return ["font-family", "font-size"]
            case .colors: return ["foreground", "background", "palette", "background-opacity", "background-gradient"]
            case .window: return ["window-width", "window-height"]
            case .links: return [Config.trustedDomainKey]
            }
        }

        /// The page whose top shows a problem with the key. Lines with no key, or one upaa does not know, go to General.
        static func of(_ key: String) -> Page { allCases.first { $0.keys.contains(key) } ?? .general }
    }

    /// Writes a setting to the config file: Config.save's key, values and palette entry.
    private let save: (_ key: String, _ values: [String], _ entry: Int?) -> Void
    private var config: Config
    private var problems: [(key: String, text: String)] = []
    private var page = Page.general
    private let sidebar = NSTableView()
    private let heading = NSTextField(labelWithString: "")
    private let pageScroll = NSScrollView()
    private var pages: [Page: NSView] = [:]
    /// The top of each page: what could not be used of its settings. Hidden when there is none.
    private var banners: [Page: (row: NSView, text: NSTextField)] = [:]
    /// The colors shown are the ones for light or dark mode, whichever the window is in, so a switch shows them again.
    private var appearance: NSKeyValueObservation?

    /// The app's language, each item's represented object its code; "" follows the Mac's.
    private let languageButton = NSPopUpButton()
    /// Light or dark mode for the app, or the Mac's, in that order (appearanceChoices).
    private let appearanceControl = NSSegmentedControl(
        labels: [String(localized: "System"), String(localized: "Light"), String(localized: "Dark")], trackingMode: .selectOne,
        target: nil, action: nil)
    private let mascotSwitch = NSSwitch()
    private let chimeSwitch = NSSwitch()
    /// What the hourly bubble says, which leaves out Claude while upaa does not work with it.
    private let chimeDetail = NSTextField(wrappingLabelWithString: "")
    private let updateSwitch = NSSwitch()
    /// The panels a window has, whether upaa works with Claude Code and keeps the Mac awake while it works, whether it
    /// uses macOS's notifications, and whether a password asked for turns on Secure Keyboard Entry: each switch's key in
    /// the file, and the setting it shows.
    private let featureSwitches: [(key: String, setting: KeyPath<Config, Bool>, control: NSSwitch)] =
        [("changes-panel", \.changesPanel, NSSwitch()), ("links-panel", \.linksPanel, NSSwitch()),
         ("usage-panel", \.usagePanel, NSSwitch()), ("claude", \.claude, NSSwitch()),
         ("claude-keep-awake", \.claudeKeepAwake, NSSwitch()), ("notifications", \.notifications, NSSwitch()),
         ("macos-auto-secure-input", \.autoSecureInput, NSSwitch())]
    private func featureSwitch(_ key: String) -> NSSwitch { featureSwitches.first { $0.key == key }!.control }
    /// How many days closed tabs are kept, each item's tag; 0 until upaa quits.
    private let retentionButton = NSPopUpButton()
    /// The app the Changes panel opens files in, each item's represented object its bundle identifier; "" the default app.
    private let editorButton = NSPopUpButton()

    private let preview = NSTextField(wrappingLabelWithString: "")
    private let previewBox = Fill(.clear, cornerRadius: SettingsWindow.boxRadius)
    private let fontButton = FontPicker()
    private let sizeField = NSTextField()
    private let sizeStepper = NSStepper()
    /// One row per fallback: a grip that drags it, its place, a menu of every family and a button that removes it.
    private let fallbacks = Rows(views: [])
    private let families = NSFontManager.shared.availableFontFamilies

    private let colorMode = NSSegmentedControl(
        labels: [String(localized: "Follow Light and Dark"), String(localized: "Choose")], trackingMode: .selectOne,
        target: nil, action: nil)
    private let foregroundWell = NSColorWell()
    private let backgroundWell = NSColorWell()
    /// background-opacity and background-gradient, each with its percentage beside it.
    private let opacity = (slider: NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil), label: NSTextField(labelWithString: ""))
    private let gradient = (slider: NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil), label: NSTextField(labelWithString: ""))
    private let paletteWells = (0..<SettingsWindow.paletteShown).map { _ in NSColorWell() }

    private let widthField = NSTextField()
    private let widthStepper = NSStepper()
    private let heightField = NSTextField()
    private let heightStepper = NSStepper()

    /// One row per trusted domain, with a button that stops trusting it; its tag is the domain's place in the list.
    private let trustedRows = Rows(views: [])
    /// Stop Trusting All…, which does nothing while no domain is trusted.
    private let stopTrusting = NSButton(title: String(localized: "Stop Trusting All…"), target: nil, action: nil)

    /// The window's size and parts (A3-style mockup of #119): the sidebar, the page's heading, its margins, the
    /// bottom bar, and the space between groups, between a group's parts and inside a row. Licenses is laid out with them too.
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
    private static let groupSpacing: CGFloat = 14
    private static let groupPartSpacing: CGFloat = 6
    private static let groupLabelInset: CGFloat = 4
    private static let rowPadding = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
    private static let rowMinHeight: CGFloat = 40
    static let spacing: CGFloat = 8
    /// The space between the bottom bar's sentence and the config file's place, one space's width.
    private static let noteSpacing: CGFloat = 3
    private static let boxRadius: CGFloat = 10
    /// A group's box, faint on the window's background (the mockup's --group).
    private static let groupFill = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 1, alpha: 0.55)
    }
    private static let previewPadding: CGFloat = 12
    /// The box of what could not be used, as the mockup draws it: its padding, and the design's orange (dark mode's,
    /// in both modes) as a faint fill and as its edge.
    private static let bannerPadding = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
    /// The box's fill and edge: the design's orange, faint.
    private static let bannerAlpha = (fill: CGFloat(0.14), edge: CGFloat(0.4))
    /// The preview's sample: a prompt, then Japanese beside Latin letters that look alike, to see their widths.
    private static let previewText = "~/upaa ❯ zig build -Doptimize=ReleaseFast\n日本語 と English 0O 1lI {}[]"
    private static let fontWidth: CGFloat = 220
    private static let numberWidth: CGFloat = 52
    private static let sliderWidth: CGFloat = 160
    private static let wellSize = NSSize(width: 44, height: 24)
    /// The palette's entries shown, the 16 that programs name most (the rest are written in the file), in rows of 8.
    private static let paletteShown = 16
    private static let paletteColumns = 8
    private static let paletteWellHeight: CGFloat = 22
    /// Font sizes are shown to a tenth of a point.
    private static let sizeFractionDigits = 1
    /// The appearance control's segments, in order: the Mac's mode (nil), then light and dark.
    private static let appearanceChoices: [NSAppearance.Name?] = [nil, .aqua, .darkAqua]
    /// The languages the menu offers after the Mac's, by code.
    private static let languageChoices = Config.languages.values.sorted()
    /// The days the retention menu offers; 0 keeps closed tabs until upaa quits. Another value in the file is added.
    private static let retentionChoices = [0, 1, 7, 30]
    /// NSFontManager's weight for a regular face, from its scale of 0 to 15.
    static let regularWeight = 5
    /// The field a domain is typed into, in Add Domain's sheet.
    private static let domainFieldWidth: CGFloat = 260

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
        TabbedWindow.keepOnScreen(window)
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

        languageButton.selectItem(at: config.language.flatMap { Self.languageChoices.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        appearanceControl.selectedSegment = Self.appearanceChoices.firstIndex(of: config.appearance) ?? 0
        mascotSwitch.state = config.mascot ? .on : .off
        chimeSwitch.state = config.mascotChime ? .on : .off
        chimeSwitch.isEnabled = config.mascot
        chimeDetail.stringValue = config.claude
            ? String(localized: "In a bubble, with how many tabs Claude is waiting in.") : String(localized: "In a bubble.")
        updateSwitch.state = config.autoUpdate ? .on : .off
        for (_, setting, control) in featureSwitches { control.state = config[keyPath: setting] ? .on : .off }
        featureSwitch("claude-keep-awake").isEnabled = config.claude
        retentionButton.removeAllItems()
        for days in Set(Self.retentionChoices + [config.closedTabDays]).sorted() {
            retentionButton.addItem(withTitle: days == 0
                ? String(localized: "Until upaa Quits")
                : Self.dayFormatter.string(from: DateComponents(day: days)) ?? "\(days)")
            retentionButton.lastItem?.tag = days
        }
        retentionButton.selectItem(withTag: config.closedTabDays)
        editorButton.removeAllItems()
        let installed = Editor.installed
        var editors: [(id: String, name: String)] = [("", String(localized: "Default App"))] + installed
        // An app the file names that is not on this Mac shows as its bundle identifier.
        if !config.editor.isEmpty, !installed.contains(where: { $0.id == config.editor }) {
            editors.append((config.editor, config.editor))
        }
        for editor in editors {
            editorButton.addItem(withTitle: editor.name)
            editorButton.lastItem?.representedObject = editor.id
        }
        editorButton.selectItem(at: editors.firstIndex { $0.id == config.editor } ?? 0)

        Self.select(config.fontFamilies.first, in: fontButton)
        sizeField.doubleValue = config.fontSize
        sizeStepper.doubleValue = config.fontSize
        fallbacks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        config.fontFamilies.dropFirst().forEach(addFallbackRow)

        colorMode.selectedSegment = config.customColors ? 1 : 0
        for well in [foregroundWell, backgroundWell] { well.isEnabled = config.customColors }
        for (control, value) in [(opacity, config.backgroundOpacity), (gradient, config.backgroundGradient)] {
            control.slider.doubleValue = value
            control.label.stringValue = value.formatted(.percent.precision(.fractionLength(0)))
        }
        // At full opacity the ground is the plain color, so the gradient's slider has nothing to set.
        for control in [gradient.slider, gradient.label] as [NSControl] { control.isEnabled = config.gradientShown }

        widthField.integerValue = config.cols
        widthStepper.integerValue = config.cols
        heightField.integerValue = config.rows
        heightStepper.integerValue = config.rows
        trustedRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, domain) in config.trustedDomains.enumerated() {
            let remove = NSButton(image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: String(localized: "Remove"))!,
                                  target: self, action: #selector(distrustDomain(_:)))
            remove.isBordered = false
            remove.tag = index
            let row = Self.row(domain, [remove])
            trustedRows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: trustedRows.widthAnchor).isActive = true
        }
        stopTrusting.isEnabled = !config.trustedDomains.isEmpty
        showColors()
    }

    /// The colors for light or dark mode, whichever the window is in, in the wells and the preview.
    private func showColors() {
        if let colors = config.colors(dark: window?.effectiveAppearance.isDark ?? false) {
            foregroundWell.color = NSColor(rgb: colors.foreground)
            backgroundWell.color = NSColor(rgb: colors.background)
            for (well, rgb) in zip(paletteWells, colors.palette) { well.color = NSColor(rgb: rgb) }
        }
        showPreview()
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

    /// A page: the warning of what could not be used of its settings, then its groups.
    private func makePage(_ page: Page, _ groups: [NSView]) -> NSView {
        let text = NSTextField(wrappingLabelWithString: "")
        text.font = .systemFont(ofSize: Chrome.text)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let warning = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)!)
        warning.contentTintColor = Chrome.warning
        let open = NSButton(title: String(localized: "Open"), target: self, action: #selector(openFile(_:)))
        open.controlSize = .small
        let content = NSStackView(views: [warning, text, open])
        // The sign and the button stay by the first line when the text runs to more.
        content.alignment = .top
        content.spacing = Self.spacing
        content.edgeInsets = Self.bannerPadding
        // An orange box, as the mockup draws a line that could not be read.
        let banner = Fill(Chrome.warning.withAlphaComponent(Self.bannerAlpha.fill), cornerRadius: Self.boxRadius)
        banner.edge = Chrome.warning.withAlphaComponent(Self.bannerAlpha.edge)
        banner.addSubview(content)
        content.pin(to: banner)
        banners[page] = (banner, text)
        let stack = FlippedStack(views: [banner] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.groupSpacing
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: Self.margin, right: Self.margin)
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
        }
        return stack
    }

    /// Rows in a rounded box, as in System Settings, with a label above and a note below.
    private static func group(_ label: String?, _ rows: [NSView], note: String? = nil) -> NSView {
        let box = Fill(groupFill, cornerRadius: boxRadius)
        let list = Rows(views: rows)
        box.addSubview(list)
        list.pin(to: box)
        var parts: [NSView] = [box]
        if let label {
            let title = Chrome.label(label, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
            parts.insert(inset(title), at: 0)
        }
        if let note {
            let text = NSTextField(wrappingLabelWithString: note)
            text.font = .systemFont(ofSize: Chrome.smallText)
            text.textColor = .secondaryLabelColor
            parts.append(inset(text))
        }
        let stack = NSStackView(views: parts)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = groupPartSpacing
        for part in parts { part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    private static func inset(_ view: NSView) -> NSView {
        let stack = NSStackView(views: [view])
        stack.edgeInsets = NSEdgeInsets(top: 0, left: groupLabelInset, bottom: 0, right: groupLabelInset)
        return stack
    }

    /// A setting's row: its name, a line about it under that, and its control at the end.
    /// `detailField` is a detail the window changes later, in place of `detail`.
    private static func row(_ name: String, detail: String? = nil, detailField: NSTextField? = nil, _ controls: [NSView]) -> NSView {
        var names: [NSView] = [NSTextField(labelWithString: name)]
        if let text = detailField ?? detail.map(NSTextField.init(wrappingLabelWithString:)) {
            text.font = .systemFont(ofSize: Chrome.smallText)
            text.textColor = .secondaryLabelColor
            names.append(text)
        }
        let nameStack = NSStackView(views: names)
        nameStack.orientation = .vertical
        nameStack.alignment = .leading
        nameStack.spacing = 0
        nameStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [nameStack, Chrome.spacer()] + controls)
        row.spacing = spacing
        row.edgeInsets = rowPadding
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: rowMinHeight).isActive = true
        return row
    }

    // MARK: General

    private func makeGeneral() -> NSView {
        languageButton.addItem(withTitle: String(localized: "Same as System"))
        languageButton.lastItem?.representedObject = ""
        // Each language named in itself (English, 日本語), as macOS's language menus do.
        for code in Self.languageChoices {
            languageButton.addItem(withTitle: Locale(identifier: code).localizedString(forLanguageCode: code) ?? code)
            languageButton.lastItem?.representedObject = code
        }
        languageButton.target = self
        languageButton.action = #selector(languageChanged(_:))
        appearanceControl.target = self
        appearanceControl.action = #selector(appearanceChanged(_:))
        mascotSwitch.target = self
        mascotSwitch.action = #selector(mascotChanged(_:))
        chimeSwitch.target = self
        chimeSwitch.action = #selector(chimeChanged(_:))
        updateSwitch.target = self
        updateSwitch.action = #selector(updateChanged(_:))
        for (_, _, control) in featureSwitches {
            control.target = self
            control.action = #selector(featureChanged(_:))
        }
        retentionButton.target = self
        retentionButton.action = #selector(retentionChanged(_:))
        editorButton.target = self
        editorButton.action = #selector(editorChanged(_:))
        return makePage(.general, [
            Self.group(String(localized: "Display"), [
                Self.row(String(localized: "Language"), detail: String(localized: "Changes when upaa is opened again."),
                         [languageButton]),
                Self.row(String(localized: "Appearance"),
                         detail: String(localized: "When you choose the colors, terminal windows follow the background you chose."),
                         [appearanceControl]),
            ]),
            Self.group(String(localized: "Mascot"), [
                Self.row(String(localized: "Show the axolotl behind the text"),
                         detail: String(localized: "It stops while nothing happens."), [mascotSwitch]),
                Self.row(String(localized: "Tell the time on the hour"),
                         detailField: chimeDetail, [chimeSwitch]),
            ]),
            Self.group(String(localized: "Notifications"), [
                Self.row(String(localized: "Use macOS notifications"),
                         detail: String(localized: "While upaa is behind other apps. In upaa, the tab or the mascot shows a program's notification."),
                         [featureSwitch("notifications")]),
            ]),
            Self.group(String(localized: "Passwords"), [
                Self.row(String(localized: "Secure Keyboard Entry for passwords"),
                         detail: String(localized: "On while a program asks for one. Other apps cannot read the keys then, so text expanders do not work."),
                         [featureSwitch("macos-auto-secure-input")]),
            ]),
            Self.group(String(localized: "Panels"), zip([String(localized: "Changes"), String(localized: "Links"), String(localized: "Usage")],
                                                         featureSwitches).map { Self.row($0, [$1.control]) },
                       note: String(localized: "A panel turned off is taken out of the window, with its button, its menu item and its shortcut.")),
            Self.group(String(localized: "Claude Code"), [
                Self.row(String(localized: "Work with Claude Code"), [featureSwitch("claude")]),
                Self.row(String(localized: "Keep the Mac awake while Claude Code works"),
                         detail: String(localized: "The display still turns off. Closing the lid still puts the Mac to sleep."),
                         [featureSwitch("claude-keep-awake")]),
            ], note: String(localized: """
                With “Work with Claude Code” off, the tabs do not show what Claude Code does or follow its folder, a closed \
                tab does not resume its session, File has no Claude items, Claude Code started in a pane does not get the \
                skill for the upaa command, and the Mac is not kept awake.
                """)),
            Self.group(String(localized: "Updates"), [
                Self.row(String(localized: "Check for a new version every hour"),
                         detail: String(localized: "When there is one, upaa tells you; it does not update by itself."), [updateSwitch]),
            ]),
            Self.group(String(localized: "Closed Tabs"), [
                Self.row(String(localized: "Keep closed tabs for"), [retentionButton]),
            ], note: String(localized: """
                File > Recent Tabs lists them, and opening one again shows its screen and scrollback above a new shell. \
                The screens are saved in your Caches folder, readable only by you; Until upaa Quits saves nothing.
                """)),
            Self.group(String(localized: "Changes"), [
                Self.row(String(localized: "Open files in"), [editorButton]),
            ], note: String(localized: """
                A click on a line of a diff opens the file at that line in Zed, Visual Studio Code, Cursor, Xcode and \
                JetBrains IDEs. The default app opens the file only.
                """)),
        ])
    }

    /// "7 days", in the user's language.
    private static let dayFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day]
        formatter.unitsStyle = .full
        return formatter
    }()

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        let code = sender.selectedItem?.representedObject as? String ?? ""
        save("language", code.isEmpty ? [] : [code], nil)
    }

    /// Light or dark is written to the file; the Mac's mode takes the line out.
    @objc private func appearanceChanged(_ sender: NSSegmentedControl) {
        let name = Self.appearanceChoices[sender.selectedSegment]
        save("appearance", name.map { [$0 == .darkAqua ? "dark" : "light"] } ?? [], nil)
    }

    @objc private func mascotChanged(_ sender: NSSwitch) {
        save("mascot", ["\(sender.state == .on)"], nil)
    }

    @objc private func chimeChanged(_ sender: NSSwitch) {
        save("mascot-chime", ["\(sender.state == .on)"], nil)
    }

    @objc private func featureChanged(_ sender: NSSwitch) {
        guard let key = featureSwitches.first(where: { $0.control === sender })?.key else { return }
        save(key, ["\(sender.state == .on)"], nil)
    }

    @objc private func updateChanged(_ sender: NSSwitch) {
        save("auto-update", [sender.state == .on ? "check" : "off"], nil)
    }

    @objc private func retentionChanged(_ sender: NSPopUpButton) {
        let days = sender.selectedTag()
        save("closed-tab-retention", [days == 0 ? "none" : "\(days)d"], nil)
    }

    @objc private func editorChanged(_ sender: NSPopUpButton) {
        let id = sender.selectedItem?.representedObject as? String ?? ""
        save("editor", id.isEmpty ? [] : [id], nil)
    }

    // MARK: Font

    private func makeFont() -> NSView {
        // Monospaced families for the font, each shown in its own face. Any family can be a fallback, such as a
        // Nerd Font with only icons.
        let manager = NSFontManager.shared
        let monospaced = Set((manager.availableFontNames(with: .fixedPitchFontMask) ?? []).compactMap {
            NSFont(name: $0, size: NSFont.systemFontSize)?.familyName
        })
        for family in monospaced.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            fontButton.addItem(withTitle: family)
            if let font = manager.font(withFamily: family, traits: [], weight: Self.regularWeight, size: NSFont.systemFontSize) {
                fontButton.lastItem?.attributedTitle = NSAttributedString(string: family, attributes: [.font: font])
            }
        }
        fontButton.target = self
        fontButton.action = #selector(familiesChanged(_:))
        fontButton.widthAnchor.constraint(equalToConstant: Self.fontWidth).isActive = true
        Self.number(sizeField, sizeStepper, range: Config.fontSizes, fractions: true)
        for control in [sizeField, sizeStepper] as [NSControl] {
            control.target = self
            control.action = #selector(sizeChanged(_:))
        }

        previewBox.addSubview(preview)
        preview.pin(to: previewBox, inset: Self.previewPadding)
        preview.stringValue = Self.previewText

        let add = NSButton(title: String(localized: "Add"), image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!,
                           target: self, action: #selector(addFallback(_:)))
        add.imagePosition = .imageLeading
        add.controlSize = .small

        return makePage(.font, [
            previewBox,
            Self.group(nil, [
                Self.row(String(localized: "Font"), detail: String(localized: "A monospaced font on this Mac."), [fontButton]),
                Self.row(String(localized: "Size"), detail: String(localized: "Cmd-+ and Cmd-− change it too; Cmd-0 comes back to this size."),
                         [sizeField, sizeStepper, NSTextField(labelWithString: String(localized: "pt"))]),
            ]),
            Self.group(String(localized: "Fallbacks"), [fallbacks, Self.row("", [add])],
                       note: String(localized: """
                           Characters the font lacks (such as Nerd Font icons) are drawn with the first fallback that has \
                           them, from the top. Drag a fallback by its handle to move it.
                           """)),
        ])
    }

    /// The preview in the chosen font and size, in the terminal's colors.
    private func showPreview() {
        let manager = NSFontManager.shared
        let size = sizeField.doubleValue
        preview.font = fontButton.titleOfSelectedItem
            .flatMap { manager.font(withFamily: $0, traits: [], weight: Self.regularWeight, size: size) }
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        guard let colors = config.colors(dark: window?.effectiveAppearance.isDark ?? false) else { return }
        preview.textColor = NSColor(rgb: colors.foreground)
        previewBox.color = NSColor(rgb: colors.background)
    }

    private func addFallbackRow(_ family: String) {
        let grip = Grip(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: String(localized: "Move"))!)
        grip.contentTintColor = .tertiaryLabelColor
        grip.onDrop = { [weak self] in self?.familiesChanged(nil) }
        let button = FontPicker()
        button.addItems(withTitles: families)
        Self.select(family, in: button)
        button.target = self
        button.action = #selector(familiesChanged(_:))
        button.widthAnchor.constraint(equalToConstant: Self.fontWidth).isActive = true
        let remove = NSButton(image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: String(localized: "Remove"))!,
                              target: self, action: #selector(removeFallback(_:)))
        remove.isBordered = false
        let row = NSStackView(views: [grip, Chrome.spacer(), button, remove])
        row.spacing = Self.spacing
        row.edgeInsets = Self.rowPadding
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.rowMinHeight).isActive = true
        fallbacks.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: fallbacks.widthAnchor).isActive = true
    }

    /// Selects family, adding it if the list lacks it (a name the file gives that is not a family name, or a font
    /// that is not installed), so that what the file says is kept.
    private static func select(_ family: String?, in button: NSPopUpButton) {
        guard let family else { return }
        if button.item(withTitle: family) == nil { button.addItem(withTitle: family) }
        button.selectItem(withTitle: family)
    }

    /// A new fallback starts as the first Nerd Font installed, the usual reason to add one.
    @objc private func addFallback(_ sender: Any?) {
        addFallbackRow(families.first { $0.localizedCaseInsensitiveContains("Nerd Font") } ?? families.first ?? "")
        familiesChanged(nil)
    }

    @objc private func removeFallback(_ sender: NSButton) {
        sender.superview?.removeFromSuperview()
        familiesChanged(nil)
    }

    /// The font, then its fallbacks from the top, one font-family line each.
    @objc private func familiesChanged(_ sender: Any?) {
        guard let font = fontButton.titleOfSelectedItem else { return }
        let chosen = fallbacks.arrangedSubviews.compactMap { $0.subviews.compactMap { $0 as? NSPopUpButton }.first?.titleOfSelectedItem }
        save("font-family", ([font] + chosen).map { "\"\($0)\"" }, nil)
        showPreview()
    }

    @objc private func sizeChanged(_ sender: NSControl) {
        if sender === sizeStepper { sizeField.doubleValue = sizeStepper.doubleValue } else { sizeStepper.doubleValue = sizeField.doubleValue }
        save("font-size", [String(format: "%g", sizeField.doubleValue)], nil)
        showPreview()
    }

    // MARK: Colors

    private func makeColors() -> NSView {
        colorMode.target = self
        colorMode.action = #selector(colorModeChanged(_:))
        for well in [foregroundWell, backgroundWell] + paletteWells {
            well.target = self
            well.action = #selector(colorChanged(_:))
            well.isContinuous = false
        }
        for well in [foregroundWell, backgroundWell] {
            well.widthAnchor.constraint(equalToConstant: Self.wellSize.width).isActive = true
            well.heightAnchor.constraint(equalToConstant: Self.wellSize.height).isActive = true
        }
        for control in [opacity, gradient] {
            control.slider.target = self
            control.slider.action = #selector(fractionChanged(_:))
            control.slider.isContinuous = false
            control.slider.widthAnchor.constraint(equalToConstant: Self.sliderWidth).isActive = true
            control.label.font = .monospacedDigitSystemFont(ofSize: Chrome.text, weight: .regular)
            control.label.alignment = .right
            control.label.widthAnchor.constraint(equalToConstant: Self.numberWidth).isActive = true
        }

        // Rows of paletteColumns columns of one width, each as wide as the row allows (the mockup's grid).
        let swatchRow = NSStackView(views: stride(from: 0, to: paletteWells.count, by: Self.paletteColumns).map { start in
            let wells = paletteWells[start..<min(start + Self.paletteColumns, paletteWells.count)]
            let row = NSStackView(views: wells.enumerated().map { offset, well in
                well.heightAnchor.constraint(equalToConstant: Self.paletteWellHeight).isActive = true
                let number = Chrome.label("\(start + offset)", size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
                let entry = NSStackView(views: [well, number])
                entry.orientation = .vertical
                entry.spacing = Self.groupPartSpacing / 2
                well.widthAnchor.constraint(equalTo: entry.widthAnchor).isActive = true
                return entry as NSView
            })
            row.distribution = .fillEqually
            row.spacing = Self.spacing
            return row
        })
        swatchRow.orientation = .vertical
        swatchRow.spacing = Self.spacing
        swatchRow.edgeInsets = Self.rowPadding
        for row in swatchRow.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: swatchRow.widthAnchor,
                                       constant: -Self.rowPadding.left - Self.rowPadding.right).isActive = true
        }

        return makePage(.colors, [
            Self.group(nil, [
                Self.row(String(localized: "Colors"), [colorMode]),
                Self.row(String(localized: "Text"), detail: String(localized: "Used when you choose the colors."), [foregroundWell]),
                Self.row(String(localized: "Background"), [backgroundWell]),
                Self.row(String(localized: "Gradient"), detail: String(localized: "Shows while the background is see-through. At the left end, one plain color."),
                         [gradient.slider, gradient.label]),
                Self.row(String(localized: "Background Opacity"), detail: String(localized: "Lower lets the desktop show through. At the right end, no gradient. Text stays as it is."),
                         [opacity.slider, opacity.label]),
            ]),
            Self.group(String(localized: "Palette"), [swatchRow],
                       note: String(localized: "Click a color to change it. Colors 16 to 255 can be set with palette in the config file.")),
        ])
    }

    /// Following light and dark mode takes the foreground and background out of the file; choosing writes the ones
    /// shown now, to change from there.
    @objc private func colorModeChanged(_ sender: NSSegmentedControl) {
        let choose = sender.selectedSegment == 1
        save("foreground", choose ? [foregroundWell.color.configValue] : [], nil)
        save("background", choose ? [backgroundWell.color.configValue] : [], nil)
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        if sender === foregroundWell {
            save("foreground", [sender.color.configValue], nil)
        } else if sender === backgroundWell {
            save("background", [sender.color.configValue], nil)
        } else if let entry = paletteWells.firstIndex(of: sender) {
            save("palette", ["\(entry)=\(sender.color.configValue)"], entry)
        }
    }

    @objc private func fractionChanged(_ sender: NSSlider) {
        save(sender === opacity.slider ? "background-opacity" : "background-gradient", [String(format: "%g", sender.doubleValue)], nil)
    }

    // MARK: Window

    private func makeWindow() -> NSView {
        Self.number(widthField, widthStepper, range: Config.windowWidths)
        Self.number(heightField, heightStepper, range: Config.windowHeights)
        for control in [widthField, widthStepper, heightField, heightStepper] as [NSControl] {
            control.target = self
            control.action = #selector(windowSizeChanged(_:))
        }
        return makePage(.window, [
            Self.group(String(localized: "New Window Size"), [
                Self.row(String(localized: "Width"), [widthField, widthStepper, NSTextField(labelWithString: String(localized: "columns"))]),
                Self.row(String(localized: "Height"), [heightField, heightStepper, NSTextField(labelWithString: String(localized: "rows"))]),
            ], note: String(localized: "The size of windows opened from now on. Open windows keep theirs.")),
        ])
    }

    @objc private func windowSizeChanged(_ sender: NSControl) {
        let width = sender === widthField || sender === widthStepper
        let (field, stepper) = width ? (widthField, widthStepper) : (heightField, heightStepper)
        if sender === stepper { field.integerValue = stepper.integerValue } else { stepper.integerValue = field.integerValue }
        save(width ? "window-width" : "window-height", ["\(field.integerValue)"], nil)
    }

    // MARK: Links

    private func makeLinks() -> NSView {
        let add = NSButton(title: String(localized: "Add Domain…"), image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!,
                           target: self, action: #selector(addDomain(_:)))
        add.imagePosition = .imageLeading
        add.controlSize = .small
        stopTrusting.target = self
        stopTrusting.action = #selector(distrustAll(_:))
        stopTrusting.controlSize = .small
        return makePage(.links, [
            Self.group(String(localized: "Trusted Domains"), [trustedRows, Self.row("", [add])], note: String(localized: """
                Links to these domains and their subdomains (github.com covers gist.github.com) open without asking. \
                Each is a link-trusted-domain line in the config file.
                """)),
            Self.group(nil, [
                Self.row(String(localized: "Stop Trusting All"), detail: String(localized: "Links to any domain ask again before they open."),
                         [stopTrusting]),
            ]),
        ])
    }

    @objc private func distrustDomain(_ sender: NSButton) {
        let trusted = config.trustedDomains
        guard trusted.indices.contains(sender.tag) else { return }
        save(Config.trustedDomainKey, trusted.enumerated().filter { $0.offset != sender.tag }.map(\.element), nil)
    }

    /// Asks for a domain and trusts it, kept as a link to it would be (lowercase, without www. in front).
    @objc private func addDomain(_ sender: Any?) {
        guard let window else { return }
        let field = NSTextField(string: "")
        field.placeholderString = "example.com"
        field.setFrameSize(NSSize(width: Self.domainFieldWidth, height: field.fittingSize.height))
        let alert = NSAlert()
        alert.messageText = String(localized: "Add a Trusted Domain")
        alert.informativeText = String(localized: "Links to it and its subdomains will open without asking.")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Add"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let entry = field.stringValue.trimmingCharacters(in: .whitespaces)
            let host = config.check(entry.contains("://") ? entry : "https://" + entry).host
            guard !host.isEmpty else {
                let problem = NSAlert()
                problem.messageText = String(localized: "“\(entry)” is not a domain name.")
                // The question's sheet is still closing.
                DispatchQueue.main.async { problem.beginSheetModal(for: window) }
                return
            }
            if !config.trustedDomains.contains(host) { save(Config.trustedDomainKey, config.trustedDomains + [host], nil) }
        }
    }

    @objc private func distrustAll(_ sender: Any?) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Stop trusting every domain?")
        alert.informativeText = String(localized: "Links to any domain ask again before they open.")
        alert.addButton(withTitle: String(localized: "Stop Trusting All"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.save(Config.trustedDomainKey, [], nil) }
        }
    }

    /// A number field and its stepper, kept in range.
    private static func number<Bound: BinaryInteger>(_ field: NSTextField, _ stepper: NSStepper, range: ClosedRange<Bound>) {
        number(field, stepper, range: Double(range.lowerBound)...Double(range.upperBound), fractions: false)
    }

    private static func number(_ field: NSTextField, _ stepper: NSStepper, range: ClosedRange<Double>, fractions: Bool) {
        let formatter = NumberFormatter()
        formatter.minimum = range.lowerBound as NSNumber
        formatter.maximum = range.upperBound as NSNumber
        formatter.maximumFractionDigits = fractions ? sizeFractionDigits : 0
        field.formatter = formatter
        field.alignment = .right
        field.cell?.sendsActionOnEndEditing = true
        field.widthAnchor.constraint(equalToConstant: numberWidth).isActive = true
        stepper.minValue = range.lowerBound
        stepper.maxValue = range.upperBound
        stepper.valueWraps = false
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
    @objc private func openFile(_ sender: Any?) {
        do {
            let url = try Config.ensureFile()
            guard let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText) else {
                return NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            if let window { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }
}

/// A stack of rows with a hairline between them, as System Settings draws a group.
private final class Rows: NSStackView {
    convenience init(views: [NSView]) {
        self.init(frame: .zero)
        orientation = .vertical
        spacing = 0
        for view in views {
            addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        let line = 1 / (window?.backingScaleFactor ?? 1)
        // Above each row after the first, leaving out rows not shown (an empty list of fallbacks).
        for view in arrangedSubviews.filter({ !$0.isHidden && $0.frame.height > 0 }).dropFirst() {
            let top = isFlipped ? view.frame.minY : view.frame.maxY - line
            NSRect(x: view.frame.minX, y: top, width: view.frame.width, height: line).fill()
        }
    }
}

/// A page's stack, its first group at the top.
private final class FlippedStack: NSStackView {
    override var isFlipped: Bool { true }
}

/// A fallback's handle: dragging it up or down moves its row in the list, and dropping it runs onDrop.
private final class Grip: NSImageView {
    var onDrop: (() -> Void)?
    private var moved = false

    override var mouseDownCanMoveWindow: Bool { false }

    /// Keeps the click here, so that the drag that follows comes here too, and closes the hand while it is held.
    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let row = superview, let list = row.superview as? NSStackView else { return }
        let y = list.convert(event.locationInWindow, from: nil).y
        // The row under the pointer takes this one's place.
        guard let target = list.arrangedSubviews.firstIndex(where: { $0.frame.minY <= y && y < $0.frame.maxY }),
              let current = list.arrangedSubviews.firstIndex(of: row), target != current else { return }
        list.removeArrangedSubview(row)
        list.insertArrangedSubview(row, at: target)
        moved = true
        // The rows slide to their new places.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            context.allowsImplicitAnimation = true
            list.layoutSubtreeIfNeeded()
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        if moved { onDrop?() }
        moved = false
    }
}
