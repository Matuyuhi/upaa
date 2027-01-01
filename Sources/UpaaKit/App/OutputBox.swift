import AppKit

/// The box over a pane that shows what would go to a Claude Code (#702), when it is not all in view or only its end goes. It
/// has the keyboard: Return gives it, Escape does not, and the arrow keys scroll it.
final class OutputBox: PaneBox {
    /// The output it shows (UpaaOutput), with which the box goes. nil for a selection, and for what a running command has printed
    /// so far: the box stays as it was asked for, whatever comes after.
    let id: UInt64?
    let width: CGFloat
    /// The size of the pane that it was made for, below what floats over its top.
    let room: NSSize
    private let onAnswer: (Bool) -> Void
    /// The box took the keyboard.
    var onFocus: (() -> Void)?

    /// The height that the box needs beside its lines, about, with the space around it, so that it fits in a low pane.
    private static let heightOfRest: CGFloat = 170
    private static let fewestRows: CGFloat = 2
    private static let detailSpacing: CGFloat = 4

    init(_ text: TextForClaude, id: UInt64?, in room: NSSize, onAnswer: @escaping (Bool) -> Void) {
        self.id = id
        self.room = room
        width = min(room.width - 2 * PaneBox.margin, PaneBox.maxWidth)
        self.onAnswer = onAnswer
        super.init()
        let words = addHeading(String(localized: "Give this output to Claude?"), symbol: "bubble.left", tint: .controlAccentColor)
        var details = [Chrome.label(text.size, size: Chrome.smallText, color: .secondaryLabelColor)]
        if let command = text.command {
            let end = switch command.code {
            case nil: String(localized: "still running")
            case 0: String(localized: "succeeded")
            case let code?: String(localized: "failed (\(code))")
            }
            details[0].stringValue = "· \(end) · \(text.size)"
            details.insert(Chrome.label(TypedText.visible(command.line), size: Chrome.smallText, mono: true,
                                        color: .secondaryLabelColor, expands: true), at: 0)
        }
        // A long command line is cut short, not what follows it.
        details.last?.setContentCompressionResistancePriority(.required, for: .horizontal)
        let detail = NSStackView(views: details + [Chrome.spacer()])
        detail.spacing = Self.detailSpacing
        words.addFullWidth(detail)

        widthAnchor.constraint(equalToConstant: width).isActive = true
        let rows = ((room.height - Self.heightOfRest) / TypedLinesView.rowHeight).rounded(.down)
        let lines = TypedLinesView(text.lines, width: width - Self.insets.left - Self.insets.right,
                                   mostRows: min(max(rows, Self.fewestRows), TypedLinesView.mostRows))
        lines.heightAnchor.constraint(equalToConstant: lines.frame.height).isActive = true
        parts.addFullWidth(lines)
        addButtons([NSButton(title: String(localized: "Don't Give"), target: self, action: #selector(cancel)),
                    mainButton(String(localized: "Give"), #selector(give))])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func give() { onAnswer(true) }
    @objc private func cancel() { onAnswer(false) }

    // MARK: Keys

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?()
        return true
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    /// The keys that scroll the lines are the box's only while it has the keyboard.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { hasKeyboard && super.performKeyEquivalent(with: event) }

    /// Any other key goes nowhere: passed on, it would be typed into the terminal behind.
    override func keyDown(with event: NSEvent) {
        if event.cancels { return cancel() }
        if [.carriageReturn, .enter].contains(event.specialKey) { give() }
    }
}
