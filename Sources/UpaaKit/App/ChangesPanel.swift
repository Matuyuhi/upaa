import AppKit

/// The right panel's Changes view: the files changed in the git repository of the focused pane's directory, and the
/// diff of one of them. A change is anything in the working tree that differs from HEAD (new files included), so it is
/// every change in the repository, not only what Claude Code made. Over the files, the working tree's row and the
/// latest commits' rows pick what the files and diff are of, so a commit Claude Code made can be read too (#217).
/// Whole Diff shows every file's diff in place of one's, and a click on a line of a diff opens the file at that line
/// in the config's editor (#15): the file as it is now, even for a commit's line. A button on the line under the pointer
/// passes the line to the tab's Claude Code (#491).
/// The repositories inside the folder's (submodules, and ones git does not track), or in a folder that is not one, are
/// listed in a menu on the heading, which picks the repository shown (#259).
final class ChangesPanel: NSView {
    /// The config's editor: the bundle identifier of the app files open in (Editor).
    var editor: () -> String = { "" }
    /// A line of the diff is to go to the tab's Claude Code.
    var onAsk: ((LineMention) -> Void)?
    /// What that Claude Code is doing, nil without one.
    var claude: ClaudeStatus? {
        didSet { diffRows?.claude = claude }
    }

    private var state: GitChanges?
    /// The folder last asked for.
    private var folder: String?
    /// The repository picked from the menu, and the home it was picked in: in another home, the folder's own shows.
    private var chosen: (home: String, path: String)?
    private var selectedPath: String?
    private var selectedCommit: String?
    private var commitLimit = GitChanges.commitStep
    private var whole = false
    private var reading = false
    /// A read asked for while one was running, done once it ends.
    private var queued: String?
    private let rows = PanelRows<Row>()
    /// The second lines of the commits listed, by hash. A commit's age goes on in it, and the row stays as it is.
    private var commitDetails: [String: NSTextField] = [:]
    private(set) var diffRows: DiffRows?
    private let openButton = NSButton(title: String(localized: "Open in Editor"), target: nil, action: nil)
    private let wholeButton = NSButton(title: String(localized: "Whole Diff"), target: nil, action: nil)
    private let buttons = NSStackView()

    /// A commit's row (M5's rows, two lines high): its padding and the space between its two lines, and the HEAD
    /// capsule's padding.
    private static let commitRow = (padding: NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10), gap: CGFloat(2))
    private static let capsulePadding = NSEdgeInsets(top: 1, left: 7, bottom: 1, right: 7)
    /// The space between the two buttons.
    private static let buttonGap: CGFloat = 8
    /// Sizes from the design (A3, 5): the space above and below the button, and the diff's box, font and lines.
    private static let buttonSpace = (above: CGFloat(8), below: CGFloat(10))
    /// A file's chip (M5): its padding and corner, which make it a pill, and where the chips sit under the heading.
    static let chip = (padding: NSEdgeInsets(top: 3, left: 10, bottom: 3, right: 10), radius: CGFloat(10),
                       inset: CGFloat(2), above: CGFloat(8))
    private static let diffBox = (padding: CGFloat(6), radius: CGFloat(10), opacity: 0.8, above: CGFloat(8))
    /// A system color with an opacity stays the one of the mode it was made in, so this makes it for each (#517).
    private static let diffBoxColor = NSColor(name: nil) { appearance in
        var color = NSColor.textBackgroundColor
        appearance.performAsCurrentDrawingAppearance { color = color.withAlphaComponent(diffBox.opacity) }
        return color
    }
    private static let diffFontSize: CGFloat = 11.5
    static let diffLineHeight: CGFloat = 17
    private static let diffLineInset: CGFloat = 10
    /// The space between a heading and the note under it.
    private static let noteGap: CGFloat = 6
    /// The heading's repository menu: its padding, which puts its name where the heading's text starts, and the space
    /// between the name and the chevron.
    private static let repositoryButton = (padding: NSEdgeInsets(top: 2, left: Chrome.noteInset - chip.inset, bottom: 2,
                                                                 right: Chrome.noteInset - chip.inset),
                                           gap: CGFloat(4))
    /// In the repository menu, the space between the longest name and the change counts, which line up after it.
    private static let menuCountGap: CGFloat = 24

    override init(frame: NSRect) {
        super.init(frame: frame)
        let scroll = Chrome.scroller(rows.stack)

        openButton.target = self
        openButton.action = #selector(openInEditor)
        wholeButton.setButtonType(.pushOnPushOff)
        wholeButton.target = self
        wholeButton.action = #selector(toggleWhole)
        buttons.setViews([openButton, wholeButton], in: .center)
        buttons.spacing = Self.buttonGap
        let stack = NSStackView(views: [scroll, buttons])
        stack.orientation = .vertical
        stack.spacing = Self.buttonSpace.above
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: Self.buttonSpace.below, right: 0)
        addSubview(stack)
        stack.pin(to: self)
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        show(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Reads git in the background and redraws when something changed. directory nil (unknown) shows nothing.
    func refresh(directory: String?) {
        guard let directory else { return apply(nil) }
        folder = directory
        guard !reading else { return queued = directory }
        reading = true
        // Another repository than the one shown lists from the start.
        let selected = selectedPath, commit = selectedCommit, limit = commitLimit, whole = self.whole
        let shown = state?.root, chosen = self.chosen
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = GitChanges.read(directory: directory, chosen: chosen, selected: selected, commit: commit,
                                        limit: limit, shown: shown, whole: whole)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                self.apply(state, asked: commit)
                guard let next = self.queued else { return }
                self.queued = nil
                self.refresh(directory: next)
            }
        }
    }

    /// asked is the commit the read was for: when it is still the one picked but no longer listed, the pick goes back
    /// to the working tree, so it does not come back when the branch does. Another repository's list starts short again.
    private func apply(_ new: GitChanges?, asked: String? = nil) {
        if selectedCommit == asked { selectedCommit = new?.commit }
        if new?.root != state?.root { commitLimit = GitChanges.commitStep }
        guard new != state else {
            // The commits' ages go on also while nothing changes.
            if let new { rows.show(list(new)) }
            return
        }
        state = new
        show(new)
    }

    /// Shows the file's diff, leaving the whole diff.
    func select(_ path: String) {
        selectedPath = path
        whole = false
        if let folder { refresh(directory: folder) }
    }

    /// Shows the commit's files, or the working tree's (nil).
    private func pick(commit: String?) {
        selectedCommit = commit
        if let folder { refresh(directory: folder) }
    }

    private func listEarlierCommits() {
        commitLimit += GitChanges.commitStep
        if let folder { refresh(directory: folder) }
    }

    @objc private func toggleWhole() {
        whole = wholeButton.state == .on
        if let folder { refresh(directory: folder) }
    }

    /// Shows the repository at path, inside the state's home, from its working tree.
    func show(repository path: String) {
        guard let state else { return }
        chosen = (state.home, path)
        selectedPath = nil
        selectedCommit = nil
        if let folder { refresh(directory: folder) }
    }

    /// The panel goes on under the menu, and may show another folder by now.
    @objc func chooseRepository(_ item: NSMenuItem) {
        guard let path = item.representedObject as? String, state?.repositories.contains(where: { $0.path == path }) == true else {
            return NSSound.beep()
        }
        show(repository: path)
    }

    /// The repositories under the button, each with how many files its working tree changes, read first; counted is
    /// called once they are.
    private func openRepositoryMenu(under button: NSView, counted: @escaping () -> Void) {
        guard let state else { return counted() }
        let repositories = state.repositories, root = state.root
        DispatchQueue.global(qos: .userInitiated).async {
            let counts = repositories.map {
                GitChanges.status(in: $0.path, submodules: GitChanges.submodules(in: $0.path)).files.count
            }
            DispatchQueue.main.async { RunLoop.offMainQueue { [weak self, weak button] in
                counted()
                guard let self, let button, self.state?.repositories == repositories else { return }
                let font = NSFont.menuFont(ofSize: 0)
                let names = repositories.map { repository in
                    repository.kind == .folder ? String(localized: "\(repository.name) (This Folder)") : repository.name
                }
                // The counts line up after the longest name, at a tab stop on the right.
                let widest = names.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
                let tabs = NSMutableParagraphStyle()
                tabs.tabStops = [NSTextTab(textAlignment: .right, location: widest + Self.menuCountGap, options: [:])]
                let menu = NSMenu()
                for (index, repository) in repositories.enumerated() {
                    // The folder's own repository stands apart from those inside it.
                    if index == 1, repositories[0].kind == .folder { menu.addItem(.separator()) }
                    let title = NSMutableAttributedString(string: names[index], attributes: [.font: font,
                                                                                              .paragraphStyle: tabs])
                    let quiet: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: tabs,
                                                                .foregroundColor: NSColor.secondaryLabelColor]
                    if repository.kind == .submodule {
                        title.append(NSAttributedString(string: "  " + String(localized: "Submodule"), attributes: quiet))
                    }
                    if counts[index] > 0 { title.append(NSAttributedString(string: "\t\(counts[index])", attributes: quiet)) }
                    let item = NSMenuItem(title: names[index], action: #selector(self.chooseRepository(_:)), keyEquivalent: "")
                    item.attributedTitle = title
                    item.target = self
                    item.representedObject = repository.path
                    item.state = repository.path == root ? .on : .off
                    menu.addItem(item)
                }
                // The app's current event may be a later one than the click, in another window (TabbedWindow.menuOpened).
                (button.window?.delegate as? TabbedWindow)?.openMenu = menu
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : 0), in: button)
            } }
        }
    }

    /// Opens the selected file at its first changed line (the button shows only for one file's diff).
    @objc private func openInEditor() {
        guard let path = state?.selected else { return NSSound.beep() }
        openFile(path, line: state?.diff.first { $0.file == path && "+-".contains($0.text.first ?? " ") }?.line)
    }

    private func openFile(_ path: String, line: Int?) {
        guard let root = state?.root else { return NSSound.beep() }
        let file = URL(fileURLWithPath: root).appendingPathComponent(path)
        // A deleted file is listed too.
        guard FileManager.default.fileExists(atPath: file.path) else { return NSSound.beep() }
        Editor.open(file, line: line, in: editor())
    }

    // MARK: Drawing the rows

    private enum Row: Hashable {
        case note(String)
        case repository(String)
        case title(String, isFirst: Bool)
        case workingTree(String, isSelected: Bool)
        case commit(GitCommit, isHead: Bool, isSelected: Bool)
        case earlier
        case line
        case files([ChangedFile], selected: String?, root: String)
        /// The lines are not in it: they change in the view.
        case diff(root: String, isPast: Bool)
    }

    private func show(_ state: GitChanges?) {
        buttons.isHidden = state?.selected == nil
        // In the whole diff no file is picked out, so a click on a line opens it.
        openButton.isHidden = state?.whole == true
        wholeButton.state = state?.whole == true ? .on : .off
        rows.show(state.map(list) ?? [
            PanelRow(key: .note(String(localized: "Not a git repository")), inset: Chrome.noteInset) {
                Chrome.panelHeading(Chrome.label(String(localized: "Not a git repository"), size: Chrome.smallText,
                                                 color: .secondaryLabelColor))
            },
        ])
        if let diff = state?.diff, !diff.isEmpty { diffRows?.show(diff) } else { diffRows = nil }
    }

    private func list(_ state: GitChanges) -> [PanelRow<Row>] {
        func note(_ text: String, size: CGFloat = Chrome.text, top: CGFloat) -> PanelRow<Row> {
            PanelRow(key: .note(text), inset: Chrome.noteInset, top: top) {
                Chrome.label(text, size: size, color: .secondaryLabelColor)
            }
        }
        var list: [PanelRow<Row>] = []
        // The count stands in for a badge on the toolbar button, which a button in a group cannot show. With no changes,
        // the working tree's row says so instead.
        let count = state.changed == 0 ? String(localized: "Changes") : String(localized: "Changes \(state.changed)")
        let title = ([count] + [state.branch].compactMap { $0 }).joined(separator: " · ")
        let isFirst = state.repositories.count == 1 && state.repositories.first?.kind == .folder
        if !isFirst {
            // Over it, the repository shown, whose menu lists the others (#259).
            let name = state.repositories.first { $0.path == state.root }?.name ?? ""
            list.append(PanelRow(key: .repository(name), inset: Self.chip.inset) { [self] in
                Chrome.panelHeading(repositoryButton(name))
            })
        }
        list.append(PanelRow(key: .title(title, isFirst: isFirst), inset: Chrome.noteInset) {
            let label = Chrome.label(title, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
            return isFirst ? Chrome.panelHeading(label) : label
        })
        // The working tree, then the latest commits, the first of which is HEAD (M5 rows).
        let working = state.changed == 0
            ? String(localized: "No changes") : String(localized: "\(state.changed) not committed")
        list.append(PanelRow(key: .workingTree(working, isSelected: state.commit == nil), inset: Self.chip.inset,
                             top: Self.noteGap) { [self] in
            let detail = Chrome.label(working, size: Chrome.smallText, color: .secondaryLabelColor)
            return row(String(localized: "Working Tree"), detail: detail, selected: state.commit == nil) { [weak self] in
                self?.pick(commit: nil)
            }
        })
        let age = RelativeDateTimeFormatter(), before = commitDetails
        commitDetails = [:]
        for (index, commit) in state.commits.enumerated() {
            let detail = before[commit.hash] ?? Chrome.label("", size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
            let words = "\(commit.hash) · \(age.localizedString(for: commit.date, relativeTo: Date()))"
            if detail.stringValue != words { detail.stringValue = words }
            commitDetails[commit.hash] = detail
            let selected = state.commit == commit.hash
            list.append(PanelRow(key: .commit(commit, isHead: index == 0, isSelected: selected), inset: Self.chip.inset) { [self] in
                row(commit.subject, detail: detail, head: index == 0, selected: selected) { [weak self] in
                    self?.pick(commit: commit.hash)
                }
            })
        }
        if state.more {
            list.append(PanelRow(key: .earlier, inset: Self.chip.inset) { [weak self] in
                let earlier = Clickable(cornerRadius: Chrome.rowRadius, selected: false,
                                        [Chrome.label(String(localized: "Earlier Commits…"), size: Chrome.smallText,
                                                      color: .secondaryLabelColor)], padding: Self.commitRow.padding)
                earlier.onClick = { self?.listEarlierCommits() }
                return earlier
            })
        }
        list.append(PanelRow(key: .line, inset: Chrome.noteInset, top: Self.chip.above) {
            let rule = Fill(Chrome.line)
            rule.heightAnchor.constraint(equalToConstant: Chrome.lineWidth).isActive = true
            return rule
        })
        if state.files.isEmpty, state.commit != nil {
            // A commit that changes no file, as one made with --allow-empty.
            list.append(note(String(localized: "No changes"), top: Self.chip.above))
        } else if !state.files.isEmpty {
            // The files, as chips that wrap to the next row (M5). In the whole diff no file is picked out.
            let selected = state.whole ? nil : state.selected
            list.append(PanelRow(key: .files(state.files, selected: selected, root: state.root), inset: Self.chip.inset,
                                 top: Self.chip.above) { [self] in
                chips(state.files, selected: selected, root: state.root)
            })
        }
        guard !state.diff.isEmpty else { return list }
        let isPast = state.commit != nil
        list.append(PanelRow(key: .diff(root: state.root, isPast: isPast), top: Self.diffBox.above) { [self] in
            diffBox(root: state.root, isPast: isPast)
        })
        if state.cut {
            list.append(note(String(localized: "Showing the first \(GitChanges.maxDiffLines) lines"),
                             size: Chrome.smallText, top: Self.noteGap))
        }
        return list
    }

    /// The diff's box, whose rows are diffRows, still without lines.
    private func diffBox(root: String, isPast: Bool) -> NSView {
        let diff = DiffRows([]) { Self.diffLine($0.text, heading: $0.line == nil) }
        diff.edgeInsets = NSEdgeInsets(top: Self.diffBox.padding, left: 0, bottom: Self.diffBox.padding, right: 0)
        diff.onOpen = { [weak self] in self?.openFile($0.file, line: $0.line) }
        diff.onAsk = { [weak self] in self?.onAsk?(LineMention(line: $0, root: root, isPast: isPast)) }
        diff.claude = claude
        diffRows = diff
        let box = Fill(Self.diffBoxColor, cornerRadius: Self.diffBox.radius)
        box.addSubview(diff)
        diff.pin(to: box)
        box.toolTip = String(localized: "Click a line to open the file there")
        return box
    }

    /// The repository shown, by name, with a chevron: a click lists the others.
    private func repositoryButton(_ name: String) -> NSView {
        let label = Chrome.label(name, size: Chrome.text, weight: .semibold, mono: true)
        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.down",
                                                 accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: Chrome.smallText, weight: .semibold)) ?? NSImage())
        chevron.contentTintColor = .secondaryLabelColor
        // Spins in the chevron's place while the menu's change counts are read, as Xcode's toolbar does.
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .mini
        spinner.isHidden = true
        let button = Clickable(cornerRadius: Chrome.rowRadius, selected: false, [label, chevron, spinner],
                               spacing: Self.repositoryButton.gap, padding: Self.repositoryButton.padding)
        button.toolTip = String(localized: "Choose Repository")
        button.onClick = { [weak self, weak button] in
            // A second click while it spins reads nothing more.
            guard let button, spinner.isHidden else { return }
            chevron.isHidden = true
            spinner.isHidden = false
            spinner.startAnimation(nil)
            self?.openRepositoryMenu(under: button) {
                spinner.stopAnimation(nil)
                spinner.isHidden = true
                chevron.isHidden = false
            }
        }
        return button
    }

    /// The working tree's or a commit's row: its name, and under it the detail (a commit's short hash and age), with a
    /// HEAD capsule at the end of the name for the latest commit.
    private func row(_ name: String, detail: NSTextField, head: Bool = false, selected: Bool,
                     action: @escaping () -> Void) -> NSView {
        let title = Chrome.label(name, size: Chrome.text, weight: selected ? .medium : .regular)
        title.lineBreakMode = .byTruncatingTail
        let line = NSStackView(views: [title])
        if head {
            let capsule = Fill(Chrome.pill, cornerRadius: Chrome.rowRadius)
            let label = NSStackView(views: [Chrome.label("HEAD", size: Chrome.smallText, mono: true,
                                                         color: .secondaryLabelColor)])
            label.edgeInsets = Self.capsulePadding
            capsule.addSubview(label)
            label.pin(to: capsule)
            line.setViews([title, NSView(), capsule], in: .leading)
        }
        let row = Clickable(cornerRadius: Chrome.rowRadius, selected: selected, [line, detail], spacing: Self.commitRow.gap,
                            vertical: true, padding: Self.commitRow.padding)
        let padding = Self.commitRow.padding
        line.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -padding.left - padding.right).isActive = true
        row.onClick = action
        return row
    }

    /// One line of the diff, diffLineHeight high as in the design. A line wider than the panel wraps, as the panel is too narrow to
    /// scroll sideways through. Its text starts past the +, - or space in front and its own indentation, on every row, up
    /// to a third of the narrowest panel, so a deep one still leaves room for the text. A line starting with anything
    /// else, as @@ or git's "\ No newline at end of file", has no lead. That lead is an indent, not part of the text,
    /// with the + or - in a label of its own: as text, its spaces were a place to break, so an indented line whose first
    /// word did not fit after them broke there and left its first row empty (#75).
    /// A file's heading in the whole diff is its path, in bold.
    private static func diffLine(_ line: Substring, heading: Bool) -> NSView {
        let font = NSFont.monospacedSystemFont(ofSize: diffFontSize, weight: heading ? .semibold : .regular)
        let lead = !heading && line.first.map { "+- ".contains($0) } == true
            ? line.prefix(1) + line.dropFirst().prefix { $0 == " " || $0 == "\t" } : ""
        let height = NSMutableParagraphStyle()
        height.minimumLineHeight = diffLineHeight
        height.maximumLineHeight = diffLineHeight
        // The extra height of a line goes above its text, so the text moves up by half of it to sit in the middle.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: height, .baselineOffset: (diffLineHeight - font.ascender + font.descender) / 2,
            .foregroundColor: line.hasPrefix("@@") && !heading ? NSColor.secondaryLabelColor : .labelColor,
        ]
        let style = height.mutableCopy() as! NSMutableParagraphStyle
        style.headIndent = min(NSAttributedString(string: String(lead), attributes: [.font: font]).size().width,
                               Chrome.sidePanelWidth / 3)
        style.firstLineHeadIndent = style.headIndent
        let label = WrappingLabel(wrappingLabelWithString: "")
        // A line with nothing after its lead keeps a space, so it is still one line high.
        let body = line.dropFirst(lead.count)
        label.attributedStringValue = NSAttributedString(string: body.isEmpty ? " " : String(body),
                                                         attributes: attributes.merging([.paragraphStyle: style]) { $1 })
        label.isSelectable = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let fill = Fill(heading ? .clear : line.hasPrefix("+") ? Chrome.addedLine : line.hasPrefix("-") ? Chrome.removedLine : .clear)
        fill.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: fill.leadingAnchor, constant: diffLineInset),
            label.trailingAnchor.constraint(equalTo: fill.trailingAnchor, constant: -diffLineInset),
            label.topAnchor.constraint(equalTo: fill.topAnchor),
            label.bottomAnchor.constraint(equalTo: fill.bottomAnchor),
        ])
        if !lead.isEmpty, line.hasPrefix("+") || line.hasPrefix("-") {
            let marker = NSTextField(labelWithAttributedString: NSAttributedString(string: String(line.prefix(1)),
                attributes: attributes.merging([.foregroundColor: line.hasPrefix("+") ? Chrome.added : Chrome.removed]) { $1 }))
            fill.addSubview(marker)
            marker.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                marker.leadingAnchor.constraint(equalTo: label.leadingAnchor),
                marker.topAnchor.constraint(equalTo: label.topAnchor),
            ])
        }
        return fill
    }
}
