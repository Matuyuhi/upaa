import AppKit

/// The line under the terminal (A3, 2): the shell, the focused pane's size, and at the end what in the config could not be
/// used, Updating… while an update is being installed, and the main keys, or the chips of the folded panes in their place (#815).
final class Footer: NSView {
    /// The shell the panes start, as the footer and the tab list name it.
    static let shell =
        ProcessInfo.processInfo.environment["SHELL"].map { ($0 as NSString).lastPathComponent } ?? "sh"

    /// The space between its parts, and the problem button's symbol.
    private static let gap: CGFloat = 14
    private static let chipGap: CGFloat = 6
    private static let problemSymbolSize: CGFloat = 10

    private let size = Chrome.label("", size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
    /// The first of the problems, and how many more. A click opens Settings, which lists them all.
    private let problem = NSButton(title: "", image: NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                                                             accessibilityDescription: nil)!,
                                   target: nil, action: #selector(AppDelegate.showSettings(_:)))
    private let updating = UpdatingNote()
    private let chips = NSStackView()
    private let keys = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)

    /// The folded panes of the tab that shows.
    var folded: [FoldedPane] = [] {
        didSet {
            guard folded != oldValue else { return }
            if folded.map(\.id) != oldValue.map(\.id) {
                // In the footer, since the chips and the keys give way to each other, and hidden they draw nothing themselves.
                let fade = CATransition()
                fade.duration = Chrome.animation
                layer?.add(fade, forKey: "folded")
            }
            chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for pane in folded { chips.addArrangedSubview(PaneChip(pane) { [weak self] in self?.onOpen?(pane.id) }) }
            chips.isHidden = folded.isEmpty
            keys.isHidden = !folded.isEmpty
        }
    }
    /// The chip of a folded pane was clicked.
    var onOpen: ((ObjectIdentifier) -> Void)?

    /// What in the config could not be used, shown until a reload of the config finds none.
    var problems: [String] = [] {
        didSet {
            problem.isHidden = problems.isEmpty
            guard let first = problems.first else { return }
            problem.title = problems.count == 1 ? first : String(localized: "\(first) (\(problems.count - 1) more)")
            problem.toolTip = problems.joined(separator: "\n")
        }
    }
    /// Whether an update is being installed.
    var installing = false {
        didSet { updating.installing = installing }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        // The keys are a reminder, so where the footer is narrow they give way first, then the problem, then Updating….
        keys.lineBreakMode = .byTruncatingTail
        keys.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        problem.isBordered = false
        problem.imagePosition = .imageLeading
        problem.font = .systemFont(ofSize: Chrome.smallText)
        problem.symbolConfiguration = .init(pointSize: Self.problemSymbolSize, weight: .regular)
        problem.contentTintColor = Chrome.warning
        problem.lineBreakMode = .byTruncatingTail
        problem.setContentCompressionResistancePriority(.init(2), for: .horizontal)
        problem.isHidden = true
        chips.spacing = Self.chipGap
        chips.isHidden = true
        let parts = NSStackView(views: [
            Chrome.label(Self.shell, size: Chrome.smallText, color: .secondaryLabelColor), size,
            Chrome.label("UTF-8", size: Chrome.smallText, color: .secondaryLabelColor), Chrome.spacer(), problem, updating,
            chips, keys,
        ])
        parts.spacing = Self.gap
        addSubview(parts)
        parts.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The focused pane's size.
    func show(cols: Int, rows: Int) {
        size.stringValue = "\(cols)×\(rows)"
    }

    /// The main keys, as the config binds them (⌘D Split); a command with no key is left out.
    func showKeys(_ config: Config) {
        let commands = [("new_split:right", String(localized: "Split")), ("start_search", String(localized: "Find")),
                        ("toggle_tab_bar", String(localized: "Tabs"))]
        keys.stringValue = commands.compactMap { command, name in config.keys(for: command).map { "\($0) \(name)" } }
            .joined(separator: " · ")
    }
}
