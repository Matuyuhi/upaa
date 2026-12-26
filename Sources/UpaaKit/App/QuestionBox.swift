import AppKit

/// The box over a pane with a question of ssh's (#540, design 1): what it is for and what runs the ssh, a field for a
/// password, and the buttons. Not glass, since its buttons have words. Return in the field answers and Escape cancels.
final class QuestionBox: NSView, NSTextFieldDelegate {
    private let question: SSHQuestion
    /// nil for a question that takes no password.
    private(set) var field: NSSecureTextField?
    private let onAnswer: (String?) -> Void
    private var leaving = false
    /// The field took the keyboard.
    var onFocus: (() -> Void)?

    /// Tells when it takes the keyboard, which its delegate hears of only once something is typed.
    private final class Field: NSSecureTextField {
        var onFocus: (() -> Void)?

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            onFocus?()
            return true
        }
    }

    /// Sizes from the design: the corner, the insets, the spaces between the lines and before the field and the buttons,
    /// the lock and the space after it, and the shadow.
    private static let cornerRadius: CGFloat = 12
    private static let insets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
    private static let lineSpacing: CGFloat = 4
    private static let partSpacing: CGFloat = 10
    private static let buttonSpacing: CGFloat = 8
    private static let lockWidth: CGFloat = 18
    private static let shadow = (opacity: Float(0.25), radius: CGFloat(12), y: CGFloat(-5))

    /// place is the pane's folder. again is for a question that ssh asks once more, as the answer was wrong.
    init(_ question: SSHQuestion, by asker: SSHAsker, in place: String, again: Bool, onAnswer: @escaping (String?) -> Void) {
        self.question = question
        self.onAnswer = onAnswer
        super.init(frame: .zero)
        let ground = Fill(.windowBackgroundColor, cornerRadius: Self.cornerRadius)
        ground.edge = Chrome.line
        addSubview(ground)
        ground.pin(to: self)
        wantsLayer = true
        layer?.shadowOpacity = Self.shadow.opacity
        layer?.shadowRadius = Self.shadow.radius
        layer?.shadowOffset = CGSize(width: 0, height: Self.shadow.y)

        let lock = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)!)
        lock.symbolConfiguration = .init(pointSize: Chrome.largeText, weight: .regular)
        lock.contentTintColor = Chrome.warning
        lock.widthAnchor.constraint(equalToConstant: Self.lockWidth).isActive = true
        let source = Chrome.label(place.isEmpty ? asker.words : String(localized: "\(asker.words) (tab in \(place))"),
                                  size: Chrome.smallText, color: .secondaryLabelColor)
        // The whole command, with the host it connects to.
        source.toolTip = asker.command
        let words = NSStackView()
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = Self.lineSpacing
        words.addFullWidth(Self.wrapping(question.title, .systemFont(ofSize: Chrome.largeText, weight: .semibold)))
        words.addFullWidth(source)
        for line in question.lines {
            words.addFullWidth(Self.wrapping(line, .monospacedSystemFont(ofSize: Chrome.smallText, weight: .regular)))
        }
        if again {
            words.addFullWidth(Chrome.label(String(localized: "That was not accepted. Try again."), size: Chrome.smallText,
                                            color: Chrome.warning))
        }
        let heading = NSStackView(views: [lock, words])
        heading.alignment = .top
        // The words take the whole width. By default they would be as wide as the shortest line that does not wrap.
        heading.distribution = .fill
        heading.spacing = Self.lineSpacing

        let parts = NSStackView()
        parts.orientation = .vertical
        parts.alignment = .leading
        parts.spacing = Self.partSpacing
        parts.edgeInsets = Self.insets
        parts.addFullWidth(heading)
        // ssh waits for the security key whatever the answer.
        let refusal = question.kind == .notice ? String(localized: "Hide") : String(localized: "Cancel")
        let buttons = NSStackView(views: [Chrome.spacer(), NSButton(title: refusal, target: self, action: #selector(cancel))])
        buttons.spacing = Self.buttonSpacing
        switch question.kind {
        case .secret(let placeholder):
            let field = Field()
            field.onFocus = { [weak self] in self?.onFocus?() }
            field.placeholderString = placeholder
            field.setAccessibilityLabel(question.title)
            field.bezelStyle = .roundedBezel
            field.controlSize = .large
            field.delegate = self
            self.field = field
            parts.addFullWidth(field)
            buttons.addArrangedSubview(mainButton(String(localized: "Continue")))
        case .confirm(let title):
            buttons.addArrangedSubview(mainButton(title))
        case .notice:
            break
        }
        parts.addFullWidth(buttons)
        addSubview(parts)
        parts.pin(to: self)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(question.title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Whether the keyboard is in the box: in the field, or on a button with macOS's Keyboard navigation.
    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    /// Fades out and goes. A click goes through it meanwhile, or the keyboard could go to a field that is about to be gone.
    func leave() {
        leaving = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            animator().alphaValue = 0
        }) { [self] in removeFromSuperview() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { leaving ? nil : super.hitTest(point) }

    /// The button that answers. It has no key: Return typed into the terminal is not for it.
    private func mainButton(_ title: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(answer))
        button.bezelColor = .controlAccentColor
        return button
    }

    private static func wrapping(_ text: String, _ font: NSFont) -> NSTextField {
        let label = WrappingLabel(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = font
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    @objc private func answer() {
        let answer = field?.stringValue ?? SSHQuestion.yes
        field?.stringValue = ""
        onAnswer(answer)
    }

    @objc private func cancel() {
        field?.stringValue = ""
        onAnswer(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): answer()
        case #selector(NSResponder.cancelOperation(_:)): cancel()
        default: return false
        }
        return true
    }

    // A press on the box outside its parts is the box's. Passed on, it would start a selection in the terminal behind.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {}
}
