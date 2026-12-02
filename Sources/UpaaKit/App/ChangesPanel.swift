import AppKit

/// The right panel's Changes view: the files changed in the git repository of the focused pane's directory, and the
/// diff of one of them. A change is anything in the working tree that differs from HEAD (new files included), so it is
/// every change in the repository, not only what Claude Code made. Over the files, the working tree's row and the
/// latest commits' rows pick what the files and diff are of, so a commit Claude Code made can be read too (#217).
/// Whole Diff shows every file's diff in place of one's, and a click on a line of a diff opens the file at that line
/// in the config's editor (#15): the file as it is now, even for a commit's line.
final class ChangesPanel: NSView {
    private struct File: Equatable {
        var path: String
        var isNew: Bool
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
        var root: String
        var branch: String?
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
        guard !reading else {
            queued = (directory, full || queued?.full == true)
            return
        }
        reading = true
        // Another repository than the one shown lists from the start.
        let selected = selectedPath, commit = selectedCommit, limit = commitLimit, whole = self.whole
        let shown = state?.root
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = full ? Self.read(directory: directory, selected: selected, commit: commit, limit: limit,
                                         shown: shown, whole: whole) : nil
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
        onUpdate?(new?.branch)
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
        if let root = state?.root { refresh(directory: root) }
    }

    /// Shows the commit's files, or the working tree's (nil).
    private func pick(commit: String?) {
        selectedCommit = commit
        if let root = state?.root { refresh(directory: root) }
    }

    private func listEarlierCommits() {
        commitLimit += Self.commitStep
        if let root = state?.root { refresh(directory: root) }
    }

    @objc private func toggleWhole() {
        whole = wholeButton.state == .on
        if let root = state?.root { refresh(directory: root) }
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
        let title = ([count] + [state.branch].compactMap { $0 }).joined(separator: " · ")
        add(Chrome.panelHeading(Chrome.label(title, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)),
            inset: Chrome.noteInset)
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
                chip.onClick = { [weak self] in self?.select(file.path) }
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

    /// shown is the repository shown now: limit is for its list, so another one lists commitStep.
    private static func read(directory: String, selected: String?, commit: String?, limit: Int, shown: String?,
                             whole: Bool) -> State? {
        guard let root = git(["rev-parse", "--show-toplevel"], in: directory)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !root.isEmpty
        else { return nil }
        let limit = root == shown ? limit : commitStep
        let branch = Self.branch(in: root)
        // A repository with no commit yet has no HEAD, so only its new files show, and no commits.
        var working = (git(["diff", "HEAD", "--name-only"], in: root) ?? "").split(separator: "\n").map {
            File(path: String($0), isNew: false)
        }
        working += (git(["ls-files", "--others", "--exclude-standard"], in: root) ?? "").split(separator: "\n").map {
            File(path: String($0), isNew: true)
        }
        // One more than listed, to know whether there are earlier ones. Fields: short hash, commit time, subject.
        var commits = (git(["log", "-n", String(limit + 1), "--format=%h%x09%ct%x09%s"], in: root) ?? "")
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
        let inCommit = ["show", "--diff-merges=first-parent", "--format="]
        let files = commit.map { commit in
            (git(inCommit + ["--name-only", commit], in: root) ?? "").split(separator: "\n").map {
                File(path: String($0), isNew: false)
            }
        } ?? working
        let pick = files.first { $0.path == selected } ?? files.first
        var diff: [DiffLine] = []
        var cut = false
        // The whole diff reads the files one at a time until it has enough lines.
        let shown = whole ? files : pick.map { [$0] } ?? []
        for file in shown {
            guard diff.count < maxDiffLines else {
                cut = true
                break
            }
            let text = if let commit {
                git(inCommit + [commit, "--", file.path], in: root)
            } else if file.isNew {
                git(["diff", "--no-index", "--", "/dev/null", file.path], in: root)
            } else {
                git(["diff", "HEAD", "--", file.path], in: root)
            }
            if whole { diff.append(DiffLine(text: Substring(file.path), file: file.path, line: nil)) }
            diff += numbered(text ?? "", file: file.path)
        }
        return State(root: root, branch: branch, changed: working.count, commits: commits, more: more, commit: commit,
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

    /// The branch, or nil outside a git repository or on a detached HEAD (where git prints nothing). A repository with
    /// no commit yet still has its branch.
    private static func branch(in directory: String) -> String? {
        (git(["branch", "--show-current"], in: directory)?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Output of git, or nil if it failed. diff --no-index exits with 1 when the files differ, which is not a failure.
    private static func git(_ arguments: [String], in directory: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus <= 1 ? String(decoding: data, as: UTF8.self) : nil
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
