import AppKit

/// The second line of a FoundRow.
final class FoundLine: NSTableCellView {
    private static let othersGap: CGFloat = 14
    /// How much of the text's color the words around those found have on a chosen row's blue.
    private static let quiet: CGFloat = 0.85

    private let place: FoundPlace
    private let text = Chrome.label("", size: Chrome.smallText)

    init(_ place: FoundPlace) {
        self.place = place
        super.init(frame: .zero)
        let others = Chrome.label(place.others > 0 ? String(localized: "\(place.others) more") : "", size: Chrome.smallText,
                                  color: .secondaryLabelColor)
        others.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [text, others] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalTo: text.heightAnchor),
            text.leadingAnchor.constraint(equalTo: leadingAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: others.leadingAnchor, constant: -Self.othersGap),
            others.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        color()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { color() }
    }

    /// The words found in bold and the text's color, the rest quieter: AppKit colors a label for a chosen row by itself, but
    /// not one with colors of its own.
    private func color() {
        let chosen = backgroundStyle == .emphasized
        let ink = chosen ? NSColor.alternateSelectedControlTextColor : .labelColor
        // Such a text takes how it is cut from its paragraph, not from its label.
        let cut = NSMutableParagraphStyle()
        cut.lineBreakMode = .byTruncatingTail
        let line = NSMutableAttributedString(string: place.text, attributes: [
            .font: NSFont.systemFont(ofSize: Chrome.smallText), .paragraphStyle: cut,
            .foregroundColor: chosen ? ink.withAlphaComponent(Self.quiet) : .secondaryLabelColor,
        ])
        for word in place.words {
            line.addAttributes([.font: NSFont.boldSystemFont(ofSize: Chrome.smallText), .foregroundColor: ink], range: word)
        }
        text.attributedStringValue = line
    }
}
