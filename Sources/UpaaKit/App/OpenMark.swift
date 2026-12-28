import AppKit

/// What a ListSheet's row that is open in a tab has in place of when it was last used (#734): a window with its tab list,
/// and the words for it.
final class OpenMark: NSTableCellView {
    private static let gap: CGFloat = 4

    /// Without a description it would have macOS's own, about a split view, which VoiceOver is not to say.
    private let symbol = NSImageView(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "")!)
    private let words = Chrome.label(String(localized: "Open Now"), size: Chrome.text, weight: .medium)

    init() {
        super.init(frame: .zero)
        symbol.symbolConfiguration = .init(pointSize: Chrome.smallText, weight: .regular)
        symbol.setAccessibilityElement(false)
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        for view in [symbol, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalTo: words.heightAnchor),
            symbol.leadingAnchor.constraint(equalTo: leadingAnchor),
            words.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: Self.gap),
            words.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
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

    /// The accent color, which a chosen row has behind it.
    private func color() {
        let ink = backgroundStyle == .emphasized ? NSColor.alternateSelectedControlTextColor : .controlAccentColor
        symbol.contentTintColor = ink
        words.textColor = ink
    }
}
