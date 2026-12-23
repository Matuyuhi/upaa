import AppKit

/// How many tabs, in every window, Claude Code waits for the user in, beside the tab list's heading (#488): an orange
/// capsule with a dot, not there with none. A click lists them under it (AppDelegate.listWaitingTabs).
final class WaitingBadge: NSView {
    var count = 0 {
        didSet {
            guard count != oldValue else { return }
            // It fades in, out, and from one number to the next, in the heading, since hidden it draws nothing itself.
            let fade = CATransition()
            fade.duration = Chrome.animation
            superview?.layer?.add(fade, forKey: "waiting")
            isHidden = count == 0
            number.stringValue = String(count)
            let words = String(localized: "Tabs where Claude is waiting: \(count)")
            button.toolTip = words
            button.setAccessibilityLabel(words)
        }
    }
    private let number = Chrome.label("", size: Chrome.smallText, weight: .semibold, color: Chrome.warning)
    private let capsule = Fill(WaitingBadge.tint, cornerRadius: WaitingBadge.height / 2)
    private let button: Clickable

    /// The design's (idea 2 of 2026-12-23): the capsule, the space in from its ends and between the dot and the number.
    private static let height: CGFloat = 18
    private static let inset: CGFloat = 6
    private static let dotGap: CGFloat = 3
    private static let tint = NSColor(name: nil) { Chrome.warning.withAlphaComponent($0.isDark ? 0.2 : 0.13) }

    init() {
        let dot = NSImageView(image: NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)!)
        dot.symbolConfiguration = .init(pointSize: Chrome.dotSize, weight: .regular)
        dot.contentTintColor = Chrome.warning
        number.setContentCompressionResistancePriority(.required, for: .horizontal)
        button = Clickable(cornerRadius: Self.height / 2, selected: false, [dot, number], spacing: Self.dotGap,
                           padding: NSEdgeInsets(top: 0, left: Self.inset, bottom: 0, right: Self.inset))
        super.init(frame: .zero)
        isHidden = true
        for part in [capsule, button] {
            addSubview(part)
            part.pin(to: self)
        }
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.menuButton)
        button.onClick = { [weak self] in
            guard let self else { return }
            // The list is a menu, which holds this until it closes.
            capsule.edge = Chrome.warning
            _ = NSApp.sendAction(#selector(AppDelegate.listWaitingTabs(_:)), to: nil, from: self)
            capsule.edge = nil
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}
