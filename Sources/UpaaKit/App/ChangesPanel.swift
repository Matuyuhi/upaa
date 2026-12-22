import AppKit

/// The right panel's Changes view: the files changed in the git repository of the focused pane's directory, and the
/// diff of one of them. A change is anything in the working tree that differs from HEAD (new files included), so it is
/// every change in the repository, not only what Claude Code made. Over the files, the working tree's row and the
/// latest commits' rows pick what the files and diff are of, so a commit Claude Code made can be read too (#217).
/// Whole Diff shows every file's diff in place of one's, and a click on a line of a diff opens the file at that line
/// in the config's editor (#15): the file as it is now, even for a commit's line.
/// The repositories inside the folder's (submodules, and ones git does not track), or in a folder that is not one, are
/// listed in a menu on the heading, which picks the repository shown (#259).
final class ChangesPanel: NSView {
    private struct File: Equatable {
        var path: String
        var isNew: Bool
        /// A repository of its own (a submodule, or one git lists as a folder ending in /), which a click shows.
        var isRepository = false
    }

    /// A repository the panel can show.
    private struct Repository: Equatable {
        enum Kind {
            /// The one the folder is in.
            case folder
            case submodule
            /// One inside that git does not track, or one in a folder that is not a repository.
            case inside
        }

        var path: String
        /// As listed: the folder's own repository by its name, the others by their path from it.
        var name: String
        var kind: Kind
    }

    private struct Submodule {
        /// From the repository's root.
        var path: String
        /// Which of its changes git is set to leave out: none, untracked, dirty or all; nil when not set.
        var ignored: String?
    }

    private struct Commit: Equatable {
        /// The short hash, which also picks the commit.
        var hash: String
        var subject: String
        var date: Date
    }

    private struct DiffLine: Equatable {
        var text: Substring
        var file: String
        /// The line of the file a click opens it at: a removed line's is the line after it. nil for a file's heading
        /// in the whole diff.
        var line: Int?
    }

    private struct State: Equatable {
        /// The folder's repository, or the folder when it is not in one: what the repositories' names start from.
        var home: String
        var repositories: [Repository]
        /// The repository shown.
        var root: String
        var branch: String?
        /// The branch of the folder's repository, for the window, which names the folder.
        var folderBranch: String?
        /// How many files the working tree changes.
        var changed: Int
        var commits: [Commit]
        /// Whether the repository has commits before the ones listed.
        var more: Bool
        /// The commit whose files show, or nil for the working tree's.
        var commit: String?
        var files: [File]
        var selected: String?
        var whole: Bool
        var diff: [DiffLine]
        /// Whether the diff has more lines than it shows.
        var cut: Bool
    }

    /// After each read: the branch (nil outside a git repository or on a detached HEAD).
    var onUpdate: ((_ branch: String?) -> Void)?
    /// The config's editor: the bundle identifier of the app files open in (Editor).
    var editor: () -> String = { "" }

    private var state: State?
    /// The folder last asked for.
    private var folder: String?
    /// The repository picked from the menu, and the home it was picked in: in another home, the folder's own shows.
    private var chosen: (home: String, path: String)?
    private var selectedPath: String?
    private var selectedCommit: String?
    private var commitLimit = ChangesPanel.commitStep
    private var whole = false
    private var reading = false
    /// A read asked for while one was running, done once it ends.
    private var queued: (directory: String, full: Bool)?
    private let rows = NSStackView()
    /// The diff's lines as shown, in the order of state's diff, for a click to find its line.
    private var diffRows: NSStackView?
    private let openButton = NSButton(title: String(localized: "Open in Editor"), target: nil, action: nil)
    private let wholeButton = NSButton(title: String(localized: "Whole Diff"), target: nil, action: nil)
    private let buttons = NSStackView()

    /// Shows at most this many lines of a diff, so a huge file does not stall the window.
    private static let maxDiffLines = 400
    /// How many commits are listed, and how many more each press of Earlier Commits lists.
    private static let commitStep = 5
    /// A commit's row (M5's rows, two lines high): its padding and the space between its two lines, and the HEAD
    /// capsule's padding.
    private static let commitRow = (padding: NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10), gap: CGFloat(2))
    private static let capsulePadding = NSEdgeInsets(top: 1, left: 7, bottom: 1, right: 7)
    /// The space between the two buttons.
    private static let buttonGap: CGFloat = 8
    /// Sizes from the design (A3, 5): the space above and below the button, and the diff's box, font and lines.
    private static let buttonSpace = (above: CGFloat(8), below: CGFloat(10))
    /// A file's chip (M5): its padding and corner, which make it a pill, and where the chips sit under the heading.
    private static let chip = (padding: NSEdgeInsets(top: 3, left: 10, bottom: 3, right: 10), radius: CGFloat(10),
                               inset: CGFloat(2), above: CGFloat(8))
    private static let diffBox = (padding: CGFloat(6), radius: CGFloat(10), opacity: 0.8, above: CGFloat(8))
    private static let diffFontSize: CGFloat = 11.5
    private static let diffLineHeight: CGFloat = 17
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
        let scroll = Chrome.scroller(rows)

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
    /// With full false (the panel does not show), only the branch is read, for the window's title.
    func refresh(directory: String?, full: Bool = true) {
        guard let directory else { return apply(nil) }
        folder = directory
        guard !reading else {
            queued = (directory, full || queued?.full == true)
            return
        }
        reading = true
        // Another repository than the one shown lists from the start.
        let selected = selectedPath, commit = selectedCommit, limit = commitLimit, whole = self.whole
        let shown = state?.root, chosen = self.chosen
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = full ? Self.read(directory: directory, chosen: chosen, selected: selected, commit: commit,
                                         limit: limit, shown: shown, whole: whole) : nil
            let branch = full ? nil : Self.branch(in: directory)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                if full { self.apply(state, asked: commit) } else { self.onUpdate?(branch) }
                guard let next = self.queued else { return }
                self.queued = nil
                self.refresh(directory: next.directory, full: next.full)
            }
        }
    }

    /// asked is the commit the read was for: when it is still the one picked but no longer listed, the pick goes back
    /// to the working tree, so it does not come back when the branch does. Another repository's list starts short again.
    private func apply(_ new: State?, asked: String? = nil) {
        onUpdate?(new?.folderBranch)
        if selectedCommit == asked { selectedCommit = new?.commit }
        if new?.root != state?.root { commitLimit = Self.commitStep }
        guard new != state else { return }
        state = new
        show(new)
    }

    /// Shows the file's diff, leaving the whole diff.
    private func select(_ path: String) {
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
        commitLimit += Self.commitStep
        if let folder { refresh(directory: folder) }
    }

    @objc private func toggleWhole() {
        whole = wholeButton.state == .on
        if let folder { refresh(directory: folder) }
    }

    /// Shows the repository at path, inside the state's home, from its working tree.
    private func show(repository path: String) {
        guard let state else { return }
        chosen = (state.home, path)
        selectedPath = nil
        selectedCommit = nil
        if let folder { refresh(directory: folder) }
    }

    @objc private func chooseRepository(_ item: NSMenuItem) {
        if let path = item.representedObject as? String { show(repository: path) }
    }

    /// The repositories under the button, each with how many files its working tree changes, read first; counted is
    /// called once they are.
    private func openRepositoryMenu(under button: NSView, counted: @escaping () -> Void) {
        guard let state else { return counted() }
        let repositories = state.repositories, root = state.root
        DispatchQueue.global(qos: .userInitiated).async {
            let counts = repositories.map { Self.status(in: $0.path, submodules: Self.submodules(in: $0.path)).files.count }
            DispatchQueue.main.async { [weak self, weak button] in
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
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : 0), in: button)
            }
        }
    }

    /// Opens the selected file at its first changed line (the button shows only for one file's diff).
    @objc private func openInEditor() {
        guard let path = state?.selected else { return NSSound.beep() }
        openFile(path, line: state?.diff.first { $0.file == path && "+-".contains($0.text.first ?? " ") }?.line)
    }

    @objc private func openLine(_ click: NSClickGestureRecognizer) {
        guard let state, let diffRows else { return }
        let point = click.location(in: diffRows)
        guard let index = diffRows.arrangedSubviews.firstIndex(where: { $0.frame.contains(point) }),
              index < state.diff.count
        else { return }
        openFile(state.diff[index].file, line: state.diff[index].line)
    }

    private func openFile(_ path: String, line: Int?) {
        guard let root = state?.root else { return NSSound.beep() }
        let file = URL(fileURLWithPath: root).appendingPathComponent(path)
        // A deleted file is listed too.
        guard FileManager.default.fileExists(atPath: file.path) else { return NSSound.beep() }
        Editor.open(file, line: line, in: editor())
    }

    // MARK: Drawing the rows

    private func show(_ state: State?) {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        diffRows = nil
        buttons.isHidden = state?.selected == nil
        // In the whole diff no file is picked out, so a click on a line opens it.
        openButton.isHidden = state?.whole == true
        wholeButton.state = state?.whole == true ? .on : .off
        guard let state else {
            add(Chrome.panelHeading(Chrome.label(String(localized: "Not a git repository"), size: Chrome.smallText,
                                                color: .secondaryLabelColor)), inset: Chrome.noteInset)
            return
        }
        // The count stands in for a badge on the toolbar button, which a button in a group cannot show. With no changes,
        // the working tree's row says so instead.
        let count = state.changed == 0 ? String(localized: "Changes") : String(localized: "Changes \(state.changed)")
        let title = Chrome.label(([count] + [state.branch].compactMap { $0 }).joined(separator: " · "), size: Chrome.smallText,
                                 weight: .semibold, color: .secondaryLabelColor)
        if state.repositories.count > 1 || state.repositories.first?.kind != .folder {
            // Over it, the repository shown, whose menu lists the others (#259).
            add(Chrome.panelHeading(repositoryButton(state)), inset: Self.chip.inset)
            add(title, inset: Chrome.noteInset)
        } else {
            add(Chrome.panelHeading(title), inset: Chrome.noteInset)
        }
        // The working tree, then the latest commits, the first of which is HEAD (M5 rows).
        let working = state.changed == 0
            ? String(localized: "No changes") : String(localized: "\(state.changed) not committed")
        add(row(String(localized: "Working Tree"), detail: working, selected: state.commit == nil) { [weak self] in
            self?.pick(commit: nil)
        }, inset: Self.chip.inset, top: Self.noteGap)
        let age = RelativeDateTimeFormatter()
        for (index, commit) in state.commits.enumerated() {
            let detail = "\(commit.hash) · \(age.localizedString(for: commit.date, relativeTo: Date()))"
            let selected = state.commit == commit.hash
            add(row(commit.subject, detail: detail, mono: true, head: index == 0, selected: selected) { [weak self] in
                self?.pick(commit: commit.hash)
            }, inset: Self.chip.inset)
        }
        if state.more {
            let earlier = Clickable(cornerRadius: Chrome.rowRadius, selected: false,
                                    [Chrome.label(String(localized: "Earlier Commits…"), size: Chrome.smallText,
                                                  color: .secondaryLabelColor)], padding: Self.commitRow.padding)
            earlier.onClick = { [weak self] in self?.listEarlierCommits() }
            add(earlier, inset: Self.chip.inset)
        }
        let rule = Fill(Chrome.line)
        rule.heightAnchor.constraint(equalToConstant: Chrome.lineWidth).isActive = true
        add(rule, inset: Chrome.noteInset, top: Self.chip.above)
        if state.files.isEmpty, state.commit != nil {
            // A commit that changes no file, as one made with --allow-empty.
            add(Chrome.label(String(localized: "No changes"), size: Chrome.text, color: .secondaryLabelColor),
                inset: Chrome.noteInset, top: Self.chip.above)
        } else if !state.files.isEmpty {
            // The files, as chips that wrap to the next row (M5).
            let chips = Flow()
            for file in state.files {
                // In the whole diff no file is picked out.
                let selected = !state.whole && file.path == state.selected
                let label = Chrome.label(file.path, size: Chrome.smallText, weight: selected ? .medium : .regular, mono: true,
                                         color: selected ? .labelColor : .secondaryLabelColor)
                let chip = Clickable(cornerRadius: Self.chip.radius, selected: selected, [label], padding: Self.chip.padding)
                // A repository inside has no diff here: a click shows it.
                let inside = (state.root as NSString)
                    .appendingPathComponent(file.path.hasSuffix("/") ? String(file.path.dropLast()) : file.path)
                chip.onClick = file.isRepository ? { [weak self] in self?.show(repository: inside) }
                    : { [weak self] in self?.select(file.path) }
                chips.addSubview(chip)
            }
            add(chips, inset: Self.chip.inset, top: Self.chip.above)
        }
        guard !state.diff.isEmpty else { return }
        let diff = NSStackView()
        diff.orientation = .vertical
        diff.alignment = .leading
        diff.spacing = 0
        diff.edgeInsets = NSEdgeInsets(top: Self.diffBox.padding, left: 0, bottom: Self.diffBox.padding, right: 0)
        for line in state.diff {
            diff.addFullWidth(Self.diffLine(line.text, heading: line.line == nil))
        }
        diffRows = diff
        let box = Fill(.textBackgroundColor.withAlphaComponent(Self.diffBox.opacity), cornerRadius: Self.diffBox.radius)
        box.addSubview(diff)
        diff.pin(to: box)
        box.toolTip = String(localized: "Click a line to open the file there")
        box.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(openLine(_:))))
        add(box, top: Self.diffBox.above)
        if state.cut {
            add(Chrome.label(String(localized: "Showing the first \(Self.maxDiffLines) lines"), size: Chrome.smallText,
                             color: .secondaryLabelColor), inset: Chrome.noteInset, top: Self.noteGap)
        }
    }

    /// The repository shown, by name, with a chevron: a click lists the others.
    private func repositoryButton(_ state: State) -> NSView {
        let name = state.repositories.first { $0.path == state.root }?.name ?? ""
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

    private func add(_ view: NSView, inset: CGFloat = 0, top: CGFloat = 0) {
        rows.addFullWidth(view, inset: inset)
        if let previous = rows.arrangedSubviews.dropLast().last { rows.setCustomSpacing(top, after: previous) }
    }

    /// The working tree's or a commit's row: its name, and under it the detail (a commit's short hash and age), with a
    /// HEAD capsule at the end of the name for the latest commit.
    private func row(_ name: String, detail: String, mono: Bool = false, head: Bool = false, selected: Bool,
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
        let row = Clickable(cornerRadius: Chrome.rowRadius, selected: selected,
                            [line, Chrome.label(detail, size: Chrome.smallText, mono: mono,
                                                color: .secondaryLabelColor)],
                            spacing: Self.commitRow.gap, vertical: true, padding: Self.commitRow.padding)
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

    // MARK: Reading git

    /// The folder's repository and those inside it (or, outside one, those in the folder), and the state of the one
    /// shown: chosen when it is in this home, or else the first. shown is the repository shown now: limit is for its
    /// list, so another one lists commitStep.
    private static func read(directory: String, chosen: (home: String, path: String)?, selected: String?, commit: String?,
                             limit: Int, shown: String?, whole: Bool) -> State? {
        let top = Git.run(["rev-parse", "--show-toplevel"], in: directory)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let folderRoot = top?.isEmpty == false ? top : nil
        let home = folderRoot ?? directory
        let homeSubmodules = folderRoot.map(Self.submodules(in:)) ?? []
        let homeStatus = folderRoot.map { Self.status(in: $0, submodules: homeSubmodules) }
        let homeWorking = homeStatus?.files ?? []
        var repositories: [Repository]
        if let folderRoot {
            let inside = homeSubmodules.map { ($0.path, Repository.Kind.submodule) }
                + homeWorking.filter { $0.isRepository && $0.isNew }.map { (String($0.path.dropLast()), Repository.Kind.inside) }
            repositories = [Repository(path: folderRoot, name: (folderRoot as NSString).lastPathComponent, kind: .folder)]
                + inside.sorted { $0.0 < $1.0 }.map {
                    Repository(path: (folderRoot as NSString).appendingPathComponent($0.0), name: $0.0, kind: $0.1)
                }
        } else {
            repositories = repositoriesInside(directory)
        }
        let picked = chosen.flatMap { chosen -> Repository? in
            guard chosen.home == home, chosen.path.hasPrefix(home + "/") else { return nil }
            if let listed = repositories.first(where: { $0.path == chosen.path }) { return listed }
            // One inside a repository inside, opened from its chip, is listed while it shows.
            guard FileManager.default.fileExists(atPath: chosen.path + "/.git") else { return nil }
            let deeper = Repository(path: chosen.path, name: String(chosen.path.dropFirst(home.count + 1)), kind: .inside)
            repositories.append(deeper)
            return deeper
        }
        guard let root = (picked ?? repositories.first)?.path else { return nil }
        let limit = root == shown ? limit : commitStep
        let status = (root == folderRoot ? homeStatus : nil) ?? Self.status(in: root, submodules: submodules(in: root))
        let (branch, working, settings) = status
        // One more than listed, to know whether there are earlier ones. Fields: short hash, commit time, subject.
        var commits = (Git.run(["log", "-n", String(limit + 1), "--format=%h%x09%ct%x09%s"], in: root) ?? "")
            .split(separator: "\n").compactMap { line -> Commit? in
                let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard fields.count == 3, let time = TimeInterval(fields[1]) else { return nil }
                return Commit(hash: String(fields[0]), subject: String(fields[2]),
                              date: Date(timeIntervalSince1970: time))
            }
        let more = commits.count > limit
        commits = Array(commits.prefix(limit))
        // A commit no longer listed (the branch changed) gives way to the working tree.
        let commit = commits.first { $0.hash == commit }?.hash
        // A merge's changes are those from its first parent, as on the branch it was merged into.
        let inCommit = ["show"] + Git.ownDiff + ["--diff-merges=first-parent", "--format="]
        let files = commit.map { commit in
            (Git.run(inCommit + ["--name-only", commit], in: root) ?? "").split(separator: "\n").map {
                // A submodule's change in a commit is the commit it moved to, which its diff shows.
                File(path: String($0), isNew: false)
            }
        } ?? working
        // A repository inside has no diff of its own here.
        let diffable = files.filter { !$0.isRepository }
        let pick = diffable.first { $0.path == selected } ?? diffable.first
        var diff: [DiffLine] = []
        var cut = false
        // The whole diff reads the files one at a time until it has enough lines.
        let shown = whole ? diffable : pick.map { [$0] } ?? []
        for file in shown {
            guard diff.count < maxDiffLines else {
                cut = true
                break
            }
            let text = if let commit {
                Git.run(inCommit + [commit, "--", file.path], in: root)
            } else if file.isNew {
                Git.run(["diff"] + Git.ownDiff + ["--no-index", "--", "/dev/null", file.path], in: root, settings)
            } else {
                Git.run(["diff"] + Git.ownDiff + [Self.submoduleHeads, "HEAD", "--", file.path], in: root, settings)
            }
            if whole { diff.append(DiffLine(text: Substring(file.path), file: file.path, line: nil)) }
            diff += numbered(text ?? "", file: file.path)
        }
        let folderBranch = homeStatus?.branch
        return State(home: home, repositories: repositories, root: root, branch: branch, folderBranch: folderBranch,
                     changed: working.count, commits: commits, more: more, commit: commit,
                     files: files, selected: pick?.path, whole: whole,
                     diff: Array(diff.prefix(maxDiffLines)), cut: cut || diff.count > maxDiffLines)
    }

    /// A file's diff from its first hunk on (the header lines before it are left out), each line with the line of the
    /// file it is at. A hunk's @@ line names where it starts in the file, as +start,count.
    private static func numbered(_ text: String, file: String) -> [DiffLine] {
        var next = 1
        // An empty line is a context line where diff.suppressBlankEmpty is set; only the one after the last newline is not.
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.drop { !$0.hasPrefix("@@") }.map { line in
            if line.hasPrefix("@@"),
               let start = line.split(separator: " ").first(where: { $0.hasPrefix("+") })?.dropFirst().prefix(while: \.isNumber) {
                next = Int(start) ?? next
            }
            // A deleted file's hunk starts at 0.
            let at = max(next, 1)
            if line.isEmpty || line.hasPrefix(" ") || line.hasPrefix("+") { next += 1 }
            return DiffLine(text: line, file: file, line: at)
        }
    }

    /// The branch of the repository at root (nil on a detached HEAD), and the files its working tree changes from HEAD,
    /// new ones included, from one git status rather than one git each (#297). Before the first commit every file is
    /// new. A repository inside, which git lists as a folder ending in / when it does not track it, or by its path when
    /// it is one of the submodules, is marked. settings are the repository's Git.ownSettings, for its diffs too.
    private static func status(in root: String, submodules: [Submodule])
        -> (branch: String?, files: [File], settings: Git.Settings)
    {
        // "## <branch>[...<upstream> ...]" first, then "XY <path>" each, with the old path after a rename or a copy
        // (R or C in either column: staged, or in the working tree after git add -N).
        let arguments = ["status", "--porcelain=v1", "-z", "-b", "--untracked-files=all", submoduleHeads]
        let settings = Git.ownSettings(in: root)
        var entries = (Git.run(arguments, in: root, settings) ?? "").split(separator: "\0")[...]
        var branch: String?
        var unborn = false
        if let first = entries.first, first.hasPrefix("## ") {
            entries = entries.dropFirst()
            let head = first.dropFirst(3)
            let unbornPrefix = "No commits yet on "
            if head.hasPrefix(unbornPrefix) {
                unborn = true
                branch = String(head.dropFirst(unbornPrefix.count))
            } else if head != "HEAD (no branch)" {
                branch = String(head.range(of: "...").map { head[..<$0.lowerBound] } ?? head)
            }
        }
        var files: [File] = []
        while let entry = entries.popFirst() {
            let code = entry.prefix(2)
            var path = String(entry.dropFirst(3))
            let from = code.contains("R") || code.contains("C") ? entries.popFirst().map(String.init) : nil
            // Added, moved or copied, then deleted from the working tree: what differs from HEAD is only a moved file's
            // old path, as git diff HEAD has it.
            if code.last == "D", "ARC".contains(code.first ?? " ") {
                guard code.first == "R", let from else { continue }
                path = from
            }
            let untracked = code == "??"
            let submodule = untracked ? nil : submodules.first(where: { $0.path == path })
            // As git does with ignore = all by itself: another commit is listed only once it is staged.
            if submodule?.ignored == "all", code.first == " " { continue }
            files.append(File(path: path, isNew: untracked || unborn,
                              isRepository: untracked ? path.hasSuffix("/") : submodule != nil))
        }
        // The submodules' own files are read with the settings of each, which git would not do.
        for submodule in submodules where !["dirty", "all"].contains(submodule.ignored)
            && !files.contains(where: { [submodule.path, submodule.path + "/"].contains($0.path) }) {
            let inside = status(in: (root as NSString).appendingPathComponent(submodule.path), submodules: []).files
            if inside.contains(where: { !$0.isNew || submodule.ignored != "untracked" }) {
                files.append(File(path: submodule.path, isNew: false, isRepository: true))
            }
        }
        return (branch, files, settings)
    }

    /// Has git tell only which submodules are at another commit, not which have changed files.
    private static let submoduleHeads = "--ignore-submodules=dirty"

    /// The submodules of the repository at root that are checked out, as .gitmodules names them.
    private static func submodules(in root: String) -> [Submodule] {
        let modules = (root as NSString).appendingPathComponent(".gitmodules")
        guard FileManager.default.fileExists(atPath: modules) else { return [] }
        // Each "submodule.<name>.path\n<path>", and the same with ignore, ended by a NUL.
        func values(_ source: [String], _ keys: String) -> [Substring: String] {
            var values: [Substring: String] = [:]
            for entry in (Git.run(["config"] + source + ["-z", "--get-regexp", keys], in: root) ?? "").split(separator: "\0") {
                guard let end = entry.firstIndex(of: "\n") else { continue }
                values[entry[..<end]] = String(entry[entry.index(after: end)...])
            }
            return values
        }
        let pathKey = ".path", ignoreKey = ".ignore", everyIgnoreKey: Substring = "diff.ignoresubmodules"
        let named = values(["--file", modules], #"\.(path|ignore)$"#)
        // Config goes over .gitmodules, and what it says of every submodule is for those neither names.
        let config = values([], #"^(submodule\..*\.ignore|diff\.ignoresubmodules)$"#)
        return named.filter { $0.key.hasSuffix(pathKey) }
            .map { key, path in
                let ignore: Substring = key.dropLast(pathKey.count) + ignoreKey
                return Submodule(path: path, ignored: config[ignore] ?? named[ignore] ?? config[everyIgnoreKey])
            }
            .filter { FileManager.default.fileExists(atPath: (root as NSString).appendingPathComponent($0.path + "/.git")) }
            .sorted { $0.path < $1.path }
    }

    /// The repositories directly in a folder that is not one, by name.
    private static func repositoriesInside(_ directory: String) -> [Repository] {
        let files = FileManager.default
        return ((try? files.contentsOfDirectory(atPath: directory)) ?? []).sorted()
            .filter { files.fileExists(atPath: (directory as NSString).appendingPathComponent($0 + "/.git")) }
            .map { Repository(path: (directory as NSString).appendingPathComponent($0), name: $0, kind: .inside) }
    }

    /// The branch, or nil outside a git repository or on a detached HEAD (where git prints nothing). A repository with
    /// no commit yet still has its branch.
    private static func branch(in directory: String) -> String? {
        (Git.run(["branch", "--show-current"], in: directory)?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Lays its subviews out left to right in rows, wrapping at its own width, and is as high as its rows.
private final class Flow: NSView {
    private let spacing: CGFloat = 4

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: arrange(apply: false))
    }

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        if widthChanged { invalidateIntrinsicContentSize() }
    }

    override func layout() {
        super.layout()
        arrange(apply: true)
    }

    /// Places the subviews when apply, and returns the height of their rows.
    @discardableResult private func arrange(apply: Bool) -> CGFloat {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.fittingSize
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            if apply { view.frame = NSRect(x: x, y: y, width: min(size.width, bounds.width), height: size.height) }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return y + rowHeight
    }
}

/// A label that wraps at the width the layout gives it. A wrapping NSTextField sizes its height for
/// preferredMaxLayoutWidth, so that follows its width, which changes with the panel's. The value is the width of the
/// alignment rectangle, which is narrower than the frame, so the frame's width would leave a line that only just
/// wraps measured as one line and its end cut off.
private final class WrappingLabel: NSTextField {
    override func layout() {
        super.layout()
        let width = alignmentRect(forFrame: frame).width
        if preferredMaxLayoutWidth != width { preferredMaxLayoutWidth = width }
    }
}
