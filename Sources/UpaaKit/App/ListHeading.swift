import AppKit

/// A heading over a part of a ListSheet's rows: what they are and how many, and at its end how far the search for more has
/// come, while it goes on.
final class ListHeading: NSTableCellView {
    static let height: CGFloat = 22
    private static let countGap: CGFloat = 7

    private let count = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private let progress = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    private let spinner = NSProgressIndicator()

    init(_ name: String, count: Int) {
        super.init(frame: .zero)
        let name = Chrome.label(name, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
        spinner.style = .spinning
        spinner.controlSize = .mini
        spinner.isDisplayedWhenStopped = false
        for view in [name, self.count, spinner, progress] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: leadingAnchor),
            self.count.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: Self.countGap),
            progress.trailingAnchor.constraint(equalTo: trailingAnchor),
            spinner.trailingAnchor.constraint(equalTo: progress.leadingAnchor, constant: -Chrome.dotGap),
        ])
        self.count.stringValue = String(count)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Shows how many rows there are now, and how many of all were looked through; the latter only until all were.
    func show(count: Int, seen: Int, of all: Int) {
        self.count.stringValue = String(count)
        progress.isHidden = seen >= all
        progress.stringValue = String(localized: "\(seen) of \(all) searched")
        if seen < all { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }
}
