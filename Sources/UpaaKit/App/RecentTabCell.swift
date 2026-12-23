import AppKit

/// A closed tab's name in RecentTabsList: after a sign for Claude Code or a shell, and before the number of its panes when it
/// was split.
final class RecentTabCell: NSTableCellView {
    private static let signWidth: CGFloat = 18
    private static let nameGap: CGFloat = 6
    private static let panesGap: CGFloat = 8
    private static let countGap: CGFloat = 3

    /// The symbols, and their colors while the row is not chosen.
    private var signs: [(view: NSImageView, color: NSColor)] = []

    init(_ tab: ClosedTabs.Tab) {
        super.init(frame: .zero)
        let sign = tab.claude != nil ? symbol("sparkles", "Claude Code", .systemPurple)
            : symbol("terminal", String(localized: "Shell"), .secondaryLabelColor)
        let name = Chrome.label(tab.title.replacingOccurrences(of: "\n", with: " "), size: Chrome.text)
        add([sign, name])
        NSLayoutConstraint.activate([
            sign.leadingAnchor.constraint(equalTo: leadingAnchor),
            sign.widthAnchor.constraint(equalToConstant: Self.signWidth),
            name.leadingAnchor.constraint(equalTo: sign.trailingAnchor, constant: Self.nameGap),
            name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            heightAnchor.constraint(equalTo: name.heightAnchor),
        ])
        if let count = tab.panes?.count, count > 1 { show(panes: count, after: name) }
        colorSigns()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { colorSigns() }
    }

    /// On a chosen row's own color they are as the text on it.
    private func colorSigns() {
        for sign in signs { sign.view.contentTintColor = backgroundStyle == .emphasized ? nil : sign.color }
    }

    /// Right in the cell, whose controls the table colors for a chosen row; it does not reach those in a stack view.
    private func add(_ views: [NSView]) {
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
    }

    private func show(panes: Int, after name: NSView) {
        let split = symbol("rectangle.split.2x1", String(localized: "Panes"), .secondaryLabelColor)
        let count = Chrome.label(String(panes), size: Chrome.smallText, color: .secondaryLabelColor)
        // The name gives way to them.
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        add([split, count])
        NSLayoutConstraint.activate([
            split.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: Self.panesGap),
            count.leadingAnchor.constraint(equalTo: split.trailingAnchor, constant: Self.countGap),
            count.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
    }

    private func symbol(_ name: String, _ description: String, _ color: NSColor) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: description)!)
        view.symbolConfiguration = .init(pointSize: Chrome.smallText, weight: .regular)
        signs.append((view, color))
        return view
    }
}
