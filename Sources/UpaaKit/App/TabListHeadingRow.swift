import AppKit

/// A project's heading in the tab list (#489): a button that puts its tabs away or shows them again, as a click anywhere on
/// the row does, its name, an orange dot while a Claude Code among the tabs put away waits for the user, and how many
/// tabs it has.
final class TabListHeadingRow: NSTableCellView {
    var onFold: (() -> Void)?
    var heading: TabListHeading {
        didSet { show() }
    }

    private let fold = NSButton()
    private let name = Chrome.label("", size: Chrome.text, weight: .semibold)
    private let dot = NSImageView(image: NSImage(systemSymbolName: "circle.fill",
                                                 accessibilityDescription: String(localized: "Claude is waiting"))!)
    private let count = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)

    /// Sizes from the design: the line with the name and the space over it, which sets a project apart from the one
    /// before; and from the row's edges, the button's middle, the names of the heading and its tabs, and the count.
    static let line: CGFloat = 22
    static let above: CGFloat = 6
    private static let foldMiddle: CGFloat = 9
    static let nameInset: CGFloat = 18
    private static let countInset: CGFloat = 10

    init(_ heading: TabListHeading) {
        self.heading = heading
        super.init(frame: .zero)
        fold.bezelStyle = .disclosure
        fold.setButtonType(.pushOnPushOff)
        fold.title = ""
        fold.target = self
        fold.action = #selector(pressFold)
        dot.symbolConfiguration = .init(pointSize: Chrome.dotSize, weight: .regular)
        dot.contentTintColor = Chrome.warning
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        for part in [fold, name, dot, count] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
            part.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -Self.line / 2).isActive = true
        }
        NSLayoutConstraint.activate([
            fold.centerXAnchor.constraint(equalTo: leadingAnchor, constant: Self.foldMiddle),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.nameInset),
            dot.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: Chrome.dotGap),
            count.leadingAnchor.constraint(greaterThanOrEqualTo: dot.trailingAnchor, constant: Chrome.dotGap),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.countInset),
        ])
        show()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func show() {
        fold.state = heading.folded ? .off : .on
        fold.setAccessibilityLabel(heading.name)
        name.stringValue = heading.name
        toolTip = heading.project.map { Chrome.place($0.path) }
        dot.isHidden = !heading.waits
        count.stringValue = String(heading.tabs.count)
    }

    @objc private func pressFold() { onFold?() }
}
