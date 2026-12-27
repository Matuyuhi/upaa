import AppKit

/// A heading over a part of a ListSheet's rows, across the columns: what they are and how many, and at its end how far the
/// search for more has come, while it goes on. Not a group row of the table's, which macOS sets apart by an empty line and
/// draws without a ground.
final class ListHeading: NSTableRowView {
    static let height: CGFloat = 22
    private static let countGap: CGFloat = 7
    /// How much of the text's color its ground has.
    private static let ground: CGFloat = 0.07

    /// Where the rows' text starts, from the list's edge.
    var inset: CGFloat = 0 {
        didSet {
            leading.constant = inset
            trailing.constant = -inset
        }
    }

    private let name: NSTextField
    private let count: NSTextField
    private let progress = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private let spinner = NSProgressIndicator()
    private lazy var leading = name.leadingAnchor.constraint(equalTo: leadingAnchor)
    private lazy var trailing = progress.trailingAnchor.constraint(equalTo: trailingAnchor)

    init(_ name: String, count: Int) {
        self.name = Chrome.label(name, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
        self.count = Chrome.label(String(count), size: Chrome.smallText, color: .secondaryLabelColor)
        super.init(frame: .zero)
        spinner.style = .spinning
        spinner.controlSize = .mini
        spinner.isDisplayedWhenStopped = false
        for view in [self.name, self.count, spinner, progress] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            leading, trailing,
            self.count.leadingAnchor.constraint(equalTo: self.name.trailingAnchor, constant: Self.countGap),
            spinner.trailingAnchor.constraint(equalTo: progress.leadingAnchor, constant: -Chrome.dotGap),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func drawBackground(in dirtyRect: NSRect) {
        // Not on the stripe of the row it is, so that every heading looks the same.
        NSColor.controlBackgroundColor.setFill()
        dirtyRect.fill()
        NSColor.labelColor.withAlphaComponent(Self.ground).setFill()
        dirtyRect.fill(using: .sourceOver)
    }

    /// Shows how many rows there are now, and how many of all were looked through; the latter only until all were.
    func show(count: Int, seen: Int, of all: Int) {
        self.count.stringValue = String(count)
        progress.isHidden = seen >= all
        progress.stringValue = String(localized: "\(seen) of \(all) searched")
        if seen < all { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }
}
