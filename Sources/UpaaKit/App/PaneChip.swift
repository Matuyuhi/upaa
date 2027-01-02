import AppKit

/// A folded pane in the footer (#815): where it was in its tab, what goes on in it, and its command. A command that ended since
/// it was folded colors the chip, with how it ended in words. A click opens the pane.
final class PaneChip: NSView {
    /// Sizes from the design, and the most that a long command takes.
    private static let cornerRadius: CGFloat = 6
    private static let height: CGFloat = 19
    private static let gap: CGFloat = 6
    private static let inset: CGFloat = 7
    private static let nameWidth: CGFloat = 240
    /// Where the footer is narrow the names give way, after the config's problem (Footer) and before anything else in it.
    private static let namePriority = NSLayoutConstraint.Priority(3)

    init(_ pane: FoldedPane, onClick: @escaping () -> Void) {
        super.init(frame: .zero)
        let hasFailed = if case .failed = pane.state { true } else { false }
        let ground = Fill(!pane.isNews ? Chrome.pill : hasFailed ? Chrome.removedLine : Chrome.addedLine, cornerRadius: Self.cornerRadius)
        ground.edge = Chrome.line
        let map = NSImageView(image: PaneMap.image(of: pane.tab, marking: pane.frame))
        map.contentTintColor = .labelColor
        let name = Chrome.label(pane.name, size: Chrome.smallText, mono: true)
        name.setContentCompressionResistancePriority(Self.namePriority, for: .horizontal)
        name.widthAnchor.constraint(lessThanOrEqualToConstant: Self.nameWidth).isActive = true
        var parts: [NSView] = [map, PaneChipMark(pane.state), name]
        if pane.isNews, let words = pane.state.words {
            parts.append(Chrome.label(words, size: Chrome.smallText, weight: .semibold, color: hasFailed ? Chrome.removed : Chrome.added))
        }
        // Many chips do not make the window wider.
        for part in parts where part !== name {
            part.setContentCompressionResistancePriority(.dragThatCannotResizeWindow, for: .horizontal)
        }
        let button = Clickable(cornerRadius: Self.cornerRadius, selected: false, parts, spacing: Self.gap,
                               padding: NSEdgeInsets(top: 0, left: Self.inset, bottom: 0, right: Self.inset))
        button.onClick = onClick
        let words = ([pane.name] + [pane.state.words].compactMap { $0 }).joined(separator: ", ")
        button.toolTip = words
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.button)
        button.setAccessibilityLabel(String(localized: "Folded pane: \(words)"))
        for view in [ground, button] as [NSView] {
            addSubview(view)
            view.pin(to: self)
        }
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}
