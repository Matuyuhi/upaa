import AppKit

/// The footer's Updating… with a spinner, while an update is being installed (#550): also after Later, so that something
/// always says it. A press opens the update notice.
final class UpdatingNote: NSStackView {
    var installing = false {
        didSet {
            guard installing != oldValue else { return }
            isHidden = !installing
            guard installing else { return spinner.stopAnimation(nil) }
            spinner.startAnimation(nil)
            // It only fades in: it goes as upaa quits, or as the alert of a failed update opens.
            alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Chrome.animation
                animator().alphaValue = 1
            }
        }
    }
    private let spinner = NSProgressIndicator()
    /// Where the footer is narrow, the keys and the problem give way before this (TabbedWindow.terminalArea).
    private static let keepsWidth = NSLayoutConstraint.Priority(3)

    init() {
        super.init(frame: .zero)
        spinner.style = .spinning
        spinner.controlSize = .mini
        let button = NSButton(title: String(localized: "Updating…"), target: nil,
                              action: #selector(AppDelegate.reopenUpdateNotice(_:)))
        button.isBordered = false
        button.font = .systemFont(ofSize: Chrome.smallText, weight: .medium)
        button.contentTintColor = .labelColor
        button.lineBreakMode = .byTruncatingTail
        button.setContentCompressionResistancePriority(Self.keepsWidth, for: .horizontal)
        addArrangedSubview(spinner)
        addArrangedSubview(button)
        spacing = Chrome.dotGap
        setHuggingPriority(.defaultHigh, for: .horizontal)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}
