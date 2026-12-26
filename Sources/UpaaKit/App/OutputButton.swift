import AppKit

/// The button on a command's output that puts it into a Claude Code (#702): how many lines it has, and the bubble.
final class OutputButton: NSView {
    private let button = NSButton()
    private let pill = AskPill()
    private let onPress: () -> Void
    private var shown: (size: String, isWaiting: Bool)?

    /// The space on both sides of the words and the bubble.
    private static let padding: CGFloat = 8

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        button.image = AskPill.bubble(nil)
        button.imagePosition = .imageTrailing
        button.imageHugsTitle = true
        button.isBordered = false
        button.contentTintColor = .controlAccentColor
        button.target = self
        button.action = #selector(press)
        button.setAccessibilityLabel(Self.title)
        for view in [pill, button] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private static var title: String { String(localized: "Ask Claude About Last Output") }

    /// size is how much goes (TextForClaude). With isWaiting, no Claude Code takes it, since each waits for an answer.
    func show(_ size: String, isWaiting: Bool) {
        // Called with every movement of the pointer. A tool tip that is set again would never show.
        guard shown.map({ $0 == (size, isWaiting) }) != true else { return }
        shown = (size, isWaiting)
        button.attributedTitle = NSAttributedString(string: size, attributes: [
            .font: NSFont.systemFont(ofSize: Chrome.text, weight: .medium),
            .foregroundColor: isWaiting ? NSColor.tertiaryLabelColor : NSColor.labelColor,
        ])
        button.isEnabled = !isWaiting
        button.toolTip = isWaiting ? String(localized: "Claude is waiting") : Self.title
        setFrameSize(NSSize(width: button.intrinsicContentSize.width.rounded(.up) + 2 * Self.padding, height: AskPill.height))
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        for view in [pill, button] { view.frame = bounds }
    }

    @objc private func press() { onPress() }
}
